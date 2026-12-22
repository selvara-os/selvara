#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The repositories of the offline update test (ADR-0380), in the layout of
# the public repository (suite DISTRO_REPO_SUITE, signed with the test
# key of build/scripts/test-key.sh, TEST_GNUPGHOME). Runs
# inside the build container; writes out/test/update-repo/:
#   base/  the probe package, version 1
#   good/  probe 2 and <id>-base repacked with a newer version
#   bad/   probe 3, whose configuration fails, and <id>-shell repacked
# The probe writes its version to /usr/share/<id>-update-probe/version;
# version 3 also writes /etc/<id>-update-probe-3 before it fails, so a
# rollback can be seen.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config

: "${TEST_GNUPGHOME:=/dev-state/test-gnupg}"
# The test key (build/scripts/test-key.sh, ADR-0723), never the release key;
# the guest trusts it through tests/vm/update/test-key.sh.
export GNUPGHOME="${TEST_GNUPGHOME}"
fpr="$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ -n "${fpr}" ]] || die "no test signing key in ${TEST_GNUPGHOME}: run build/scripts/test-key.sh ensure"

root="${OUT_DIR}/test/update-repo"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
rm -rf "${root}"
install -d "${root}/debs"
probe="${DISTRO_ID}-update-probe"

make_probe() {
    local version="$1" dir="${work}/probe-$1"
    install -d "${dir}/DEBIAN" "${dir}/usr/share/${probe}"
    printf '%s\n' "${version}" > "${dir}/usr/share/${probe}/version"
    cat > "${dir}/DEBIAN/control" <<CONTROL
Package: ${probe}
Version: ${version}
Architecture: all
Maintainer: ${DISTRO_MAINTAINER_NAME} <${DISTRO_MAINTAINER_EMAIL}>
Section: misc
Priority: optional
Description: probe of the offline update test
 Test package of the offline update test; never published.
CONTROL
    if [[ "${version}" == 3 ]]; then
        cat > "${dir}/DEBIAN/postinst" <<'SCRIPT'
#!/bin/sh
echo "configured" > /etc/@PROBE@-3
echo "probe 3 fails on purpose" >&2
exit 1
SCRIPT
        sed -i "s/@PROBE@/${DISTRO_ID}-update-probe/" "${dir}/DEBIAN/postinst"
        chmod 0755 "${dir}/DEBIAN/postinst"
    fi
    dpkg-deb --root-owner-group --build "${dir}" "${root}/debs/${probe}_${version}_all.deb" >/dev/null
}

# A built package with a higher version and nothing else changed.
repack() {
    local deb="$1" suffix="$2" dir name version
    dir="${work}/repack-$(basename "${deb}")"
    dpkg-deb -R "${deb}" "${dir}"
    name="$(sed -n 's/^Package: //p' "${dir}/DEBIAN/control")"
    version="$(sed -n 's/^Version: //p' "${dir}/DEBIAN/control")${suffix}"
    sed -i "s/^Version: .*/Version: ${version}/" "${dir}/DEBIAN/control"
    dpkg-deb --root-owner-group --build "${dir}" "${root}/debs/${name}_${version}_$(sed -n 's/^Architecture: //p' "${dir}/DEBIAN/control").deb" >/dev/null
    printf '%s\n' "${root}/debs/${name}_${version}_$(sed -n 's/^Architecture: //p' "${dir}/DEBIAN/control").deb"
}

make_repo() {
    local name="$1"
    shift
    local repo="${root}/${name}"
    install -d "${repo}/conf"
    cat > "${repo}/conf/distributions" <<CONF
Origin: ${DISTRO_NAME}
Label: ${DISTRO_NAME}
Suite: ${DISTRO_REPO_SUITE}
Codename: ${DISTRO_REPO_SUITE}
Architectures: amd64 arm64
Components: main
Description: ${DISTRO_NAME} offline update test
SignWith: ${fpr}
CONF
    printf 'outdir %s\n' "${repo}" > "${repo}/conf/options"
    reprepro --silent --basedir "${repo}" includedeb "${DISTRO_REPO_SUITE}" "$@"
    rm -rf "${repo}/conf" "${repo}/db"
}

for version in 1 2 3; do
    make_probe "${version}"
done
base_deb="$(ls "${OUT_DIR}/packages/distro-base/${DISTRO_ID}-base_"*_all.deb)"
shell_deb="$(ls "${OUT_DIR}/packages/distro-shell/${DISTRO_ID}-shell_"*_amd64.deb)"
newer_base="$(repack "${base_deb}" "+update1")"
newer_shell="$(repack "${shell_deb}" "+update2")"

make_repo base "${root}/debs/${probe}_1_all.deb"
make_repo good "${root}/debs/${probe}_2_all.deb" "${newer_base}"
make_repo bad "${root}/debs/${probe}_3_all.deb" "${newer_base}" "${newer_shell}"
log "test repositories in ${root}: base, good, bad (signed by ${fpr})"
