#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The repository of tests/vm/test-nvidia-complete.sh, in the layout of the
# public repository (suite DISTRO_REPO_SUITE, signed with the test key
# of build/scripts/test-key.sh, TEST_GNUPGHOME): <id>-base and <id>-desktop of
# out/packages/distro-base repacked with the version suffix +nvidia1, so
# they are an update for the installed system. Runs inside the build
# container; writes out/test/nvidia-repo/.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config

: "${TEST_GNUPGHOME:=/dev-state/test-gnupg}"
# The test key (build/scripts/test-key.sh, ADR-0723), never the release key;
# the guest trusts it through tests/vm/update/test-key.sh.
export GNUPGHOME="${TEST_GNUPGHOME}"
fpr="$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ -n "${fpr}" ]] || die "no test signing key in ${TEST_GNUPGHOME}: run build/scripts/test-key.sh ensure"

repo="${OUT_DIR}/test/nvidia-repo"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
rm -rf "${repo}"
install -d "${repo}/conf" "${work}/debs"

debs=()
for name in "${DISTRO_ID}-base" "${DISTRO_ID}-desktop"; do
    deb="$(ls "${OUT_DIR}/packages/distro-base/${name}_"*_all.deb)"
    dir="${work}/${name}"
    dpkg-deb -R "${deb}" "${dir}"
    version="$(sed -n 's/^Version: //p' "${dir}/DEBIAN/control")+nvidia1"
    sed -i "s/^Version: .*/Version: ${version}/" "${dir}/DEBIAN/control"
    # The packages of one source depend on each other's exact version.
    sed -i -E "s/(${DISTRO_ID}-[a-z-]+ \(= )([^)]*)\)/\1\2+nvidia1)/g" "${dir}/DEBIAN/control"
    dpkg-deb --root-owner-group --build "${dir}" "${work}/debs/${name}_${version}_all.deb" >/dev/null
    debs+=("${work}/debs/${name}_${version}_all.deb")
done
# The apt source package of the same version, unchanged but for it.
deb="$(ls "${OUT_DIR}/packages/distro-base/${DISTRO_ID}-apt-source_"*_all.deb)"
dpkg-deb -R "${deb}" "${work}/apt-source"
version="$(sed -n 's/^Version: //p' "${work}/apt-source/DEBIAN/control")+nvidia1"
sed -i "s/^Version: .*/Version: ${version}/" "${work}/apt-source/DEBIAN/control"
dpkg-deb --root-owner-group --build "${work}/apt-source" "${work}/debs/${DISTRO_ID}-apt-source_${version}_all.deb" >/dev/null
debs+=("${work}/debs/${DISTRO_ID}-apt-source_${version}_all.deb")

cat > "${repo}/conf/distributions" <<CONF
Origin: ${DISTRO_NAME}
Label: ${DISTRO_NAME}
Suite: ${DISTRO_REPO_SUITE}
Codename: ${DISTRO_REPO_SUITE}
Architectures: amd64 arm64
Components: main
Description: ${DISTRO_NAME} NVIDIA completion test
SignWith: ${fpr}
CONF
printf 'outdir %s\n' "${repo}" > "${repo}/conf/options"
reprepro --silent --basedir "${repo}" includedeb "${DISTRO_REPO_SUITE}" "${debs[@]}"
rm -rf "${repo}/conf" "${repo}/db"
log "test repository in ${repo} (signed by ${fpr})"
