#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The packages of the nightly channel test (ADR-0441), from the built
# selvara-base and selvara-apt-source. Runs inside the build container and
# writes out/test/nightly-channel/debs/:
#   beta1/     the packages as built, the Beta of the test
#   nightly1/  the same with the version V+nightly1, above the Beta
#   beta2/     the same with the version V+update3, the Beta catching up
# The two packages keep each other's exact-version dependency.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config

root="${OUT_DIR}/test/nightly-channel/debs"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
rm -rf "${root}"
install -d "${root}/beta1" "${root}/nightly1" "${root}/beta2"

shopt -s nullglob
sources=("${OUT_DIR}/packages/distro-base/${DISTRO_ID}-base_"*_all.deb "${OUT_DIR}/packages/distro-base/${DISTRO_ID}-apt-source_"*_all.deb)
(( ${#sources[@]} == 2 )) || die "build ${DISTRO_ID}-base first (build/scripts/build-packages.sh build distro-base)"
version="$(dpkg-deb -f "${sources[0]}" Version)"

for deb in "${sources[@]}"; do
    cp "${deb}" "${root}/beta1/"
    for variant in nightly1:+nightly1 beta2:+update3; do
        dir="${variant%%:*}" suffix="${variant#*:}"
        new="${version}${suffix}"
        tree="${work}/${dir}-$(basename "${deb}")"
        dpkg-deb -R "${deb}" "${tree}"
        sed -i -e "s/^Version: .*/Version: ${new}/" -e "s/(= ${version})/(= ${new})/g" "${tree}/DEBIAN/control"
        name="$(sed -n 's/^Package: //p' "${tree}/DEBIAN/control")"
        dpkg-deb --root-owner-group --build "${tree}" "${root}/${dir}/${name}_${new}_all.deb" >/dev/null
    done
done
log "beta ${version}, nightly ${version}+nightly1, beta catching up ${version}+update3"
