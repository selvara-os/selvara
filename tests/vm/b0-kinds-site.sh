#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container (tests/vm/test-b0-kinds.sh). A local test
# site for Software Update's kinds (Nightly 3 Block 0 items 4 and 7), signed
# with a throwaway key made here:
#   selvara/   dists/<suite>/ for canopy-nightly, canopy-beta and stable, Origin
#              and Label <name>: <id>-b0-probe 2 (1 is installed by the test),
#              plus release.json ("Canopy Beta 1 Nightly 3", kind update,
#              notes in English and Italian) and release.json.gpg
#   security/  dists/trixie-security/, Label Debian-Security: b0-sec 2
#   jammy/     dists/jammy/, a vendor repository built for Ubuntu 22.04
#   debs/      the version 1 packages the test installs first
#   key.pgp    the public key (Signed-By of the three sources)
# Usage: b0-kinds-site.sh OUT_DIR OWN_ID OWN_NAME [QUICKFIX_DEB [BOOM]]
# With BOOM (any text) the security suite also offers b0-boom 2, whose
# postinst fails: an update that cannot be installed (debs/ has b0-boom 1).
# With QUICKFIX_DEB (repository-relative path of a built package of ours) the
# site offers that package once more with a version one step higher, and has
# no release.json: what Software Update then shows is a Quick Fix.
# B0_RELEASE_NUMBER (default 3) is the number of the Nightly that release.json
# names: a test of packages built as Nightly 3 needs another one, as a
# release named like the installed system is not an update.
set -euo pipefail

OUT="${1:?usage: b0-kinds-site.sh OUT_DIR OWN_ID OWN_NAME}"
OWN="${2:?OWN_ID}"
NAME="${3:?OWN_NAME}"
QUICKFIX_DEB="${4:-}"
BOOM="${5:-}"
NUMBER="${B0_RELEASE_NUMBER:-3}"
[[ "${NUMBER}" =~ ^[0-9]+$ ]] || { echo "B0_RELEASE_NUMBER must be a number" >&2; exit 2; }
rm -rf "${OUT}"
install -d "${OUT}/debs"
GNUPGHOME="$(mktemp -d)"
export GNUPGHOME
trap 'rm -rf "${GNUPGHOME}"' EXIT
# Key and signatures dated three hours back: apt (sqv) refuses a signature
# newer than the clock of the VM, which may run behind the host's.
printf 'faked-system-time %s!\n' "$(date -u -d '-3 hours' +%Y%m%dT%H%M%S)" > "${GNUPGHOME}/gpg.conf"
gpg --batch --quiet --passphrase '' --quick-gen-key "Block 0 test site <test@localhost>" ed25519 sign never
gpg --batch --export > "${OUT}/key.pgp"

deb() { # deb DIR NAME VERSION [POSTINST]
    local dir="$1" name="$2" version="$3" root
    root="$(mktemp -d)"
    install -d "${root}/DEBIAN" "${root}/usr/share/doc/${name}"
    printf 'Package: %s\nVersion: %s\nArchitecture: all\nMaintainer: Test <test@localhost>\nSection: misc\nPriority: optional\nInstalled-Size: 1\nDescription: Block 0 test package\n Used only by tests/vm/test-b0-kinds.sh.\n' \
        "${name}" "${version}" > "${root}/DEBIAN/control"
    printf '%s %s\n' "${name}" "${version}" > "${root}/usr/share/doc/${name}/version"
    if [[ -n "${4:-}" ]]; then
        printf '#!/bin/sh\n%s\n' "$4" > "${root}/DEBIAN/postinst"
        chmod 755 "${root}/DEBIAN/postinst"
    fi
    install -d "${dir}"
    dpkg-deb --root-owner-group -Zxz -b "${root}" "${dir}/${name}_${version}_all.deb" >/dev/null
    rm -rf "${root}"
}

suite() { # suite REPO SUITE ORIGIN LABEL
    local repo="$1" name="$2" dist
    dist="${repo}/dists/${name}"
    install -d "${dist}/main/binary-amd64" "${dist}/main/binary-arm64"
    (cd "${repo}" && apt-ftparchive packages pool) > "${dist}/main/binary-amd64/Packages"
    cp "${dist}/main/binary-amd64/Packages" "${dist}/main/binary-arm64/Packages"
    apt-ftparchive -o "APT::FTPArchive::Release::Origin=$3" -o "APT::FTPArchive::Release::Label=$4" \
        -o "APT::FTPArchive::Release::Suite=${name}" -o "APT::FTPArchive::Release::Codename=${name}" \
        -o "APT::FTPArchive::Release::Architectures=amd64 arm64 all" -o "APT::FTPArchive::Release::Components=main" \
        release "${dist}" > "${dist}/Release.new"
    mv "${dist}/Release.new" "${dist}/Release"
    gpg --batch --yes --clearsign -o "${dist}/InRelease" "${dist}/Release"
    gpg --batch --yes --detach-sign -o "${dist}/Release.gpg" "${dist}/Release"
}

deb "${OUT}/debs" "${OWN}-b0-probe" 1
deb "${OUT}/debs" b0-sec 1
deb "${OUT}/debs" b0-jammy 1
deb "${OUT}/selvara/pool" "${OWN}-b0-probe" 2
deb "${OUT}/security/pool" b0-sec 2
deb "${OUT}/jammy/pool" b0-jammy 2
if [[ -n "${BOOM}" ]]; then
    deb "${OUT}/debs" b0-boom 1
    deb "${OUT}/security/pool" b0-boom 2 'echo "b0-boom: this update cannot be configured" >&2; exit 1'
fi
if [[ -n "${QUICKFIX_DEB}" ]]; then
    # The same package again, one version higher (the installed one is the
    # built one).
    work="$(mktemp -d)"
    dpkg-deb -R "${QUICKFIX_DEB}" "${work}/root"
    version="$(sed -n 's/^Version: //p' "${work}/root/DEBIAN/control")"
    sed -i "s/^Version: .*/Version: ${version}1/" "${work}/root/DEBIAN/control"
    install -d "${OUT}/selvara/pool"
    dpkg-deb --root-owner-group -Zxz -b "${work}/root" "${OUT}/selvara/pool/$(sed -n 's/^Package: //p' "${work}/root/DEBIAN/control")_${version}1_$(sed -n 's/^Architecture: //p' "${work}/root/DEBIAN/control").deb" >/dev/null
    rm -rf "${work}"
fi

for name in canopy-nightly canopy-beta stable; do
    suite "${OUT}/selvara" "${name}" "${NAME}" "${NAME}"
    [[ -z "${QUICKFIX_DEB}" ]] || continue
    cat > "${OUT}/selvara/dists/${name}/release.json" <<JSON
{
 "schema": 1,
 "label": "Canopy Beta 1 Nightly ${NUMBER}",
 "kind": "update",
 "date": "2026-11-28",
 "notes": {
  "en": "Nightly ${NUMBER} brings updates shown as releases and a steadier base.",
  "it": "Nightly ${NUMBER} mostra gli aggiornamenti come versioni e porta una base più stabile."
 }
}
JSON
    gpg --batch --yes --detach-sign -o "${OUT}/selvara/dists/${name}/release.json.gpg" "${OUT}/selvara/dists/${name}/release.json"
done
suite "${OUT}/security" trixie-security Debian Debian-Security
suite "${OUT}/jammy" jammy "Free Download Manager" "Free Download Manager"
chmod -R a+rX "${OUT}"
