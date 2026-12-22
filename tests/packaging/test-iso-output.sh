#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "${fixture}"' EXIT
cd "${fixture}"
git init -q
mkdir -p build/scripts build/live-build packages/distro-base/dpkg bin out/iso
cp "${repo}/branding.env" .
cp "${repo}/build/config.env" build/
cp "${repo}/build/scripts/"{build-iso.sh,lib.sh,render.py} build/scripts/
cp "${repo}/packages/distro-base/dpkg/@DISTRO_ID@-excludes" packages/distro-base/dpkg/

cat > bin/podman <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1 $2 $3" == "unshare rm -rf" ]]
[[ "$4" == "${PWD}/out/iso-build-user/arm64" ]]
rm -rf -- "$4"
EOF
cat > build/scripts/container.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "${BUILD_RESULT}" in
    broken) exit 23 ;;
    missing) exit 0 ;;
    empty) touch "${BUILD_WORK}/build.iso" ;;
    duplicate)
        printf 'fixture image\n' > "${BUILD_WORK}/build.iso"
        printf 'second fixture image\n' > "${BUILD_WORK}/other.iso"
        ;;
    valid) printf 'fixture image\n' > "${BUILD_WORK}/build.iso" ;;
esac
EOF
cat > bin/sha256sum <<'EOF'
#!/usr/bin/env bash
if [[ "${BUILD_RESULT}" == valid && "${CHECKSUM_RESULT:-}" == broken ]]; then
    exit 24
fi
exec /usr/bin/sha256sum "$@"
EOF
chmod +x bin/* build/scripts/container.sh
unset SUDO_UID SUDO_GID
export PATH="${fixture}/bin:${PATH}"
if [[ "$(id -u)" == 0 ]]; then
    export BUILD_WORK=out/iso-build/arm64
else
    export BUILD_WORK=out/iso-build-user/arm64
fi
# shellcheck disable=SC1091
source build/scripts/lib.sh
load_config
iso="out/iso/${DISTRO_ISO_NAME}-arm64.iso"

build() {
    BUILD_RESULT="$1" CHECKSUM_RESULT="${2:-}" bash build/scripts/build-iso.sh arm64
}

expect_failure() {
    if build "$@"; then
        echo "expected a failed build" >&2
        exit 1
    fi
    [[ ! -e "${iso}" && ! -e "${iso}.sha256" ]]
    [[ -z "$(find out/iso -mindepth 1 -maxdepth 1 -type d -print)" ]]
}

printf 'older image\n' > "${iso}"
(cd out/iso && sha256sum "${iso##*/}") > "${iso}.sha256"
expect_failure valid
[[ "$(cat "${iso}.previous")" == 'older image' ]]
[[ -s "${iso}.sha256.previous" ]]
mkdir -p out/packages/fixture
touch out/packages/fixture/fixture_all.deb
expect_failure broken
expect_failure missing
expect_failure empty
expect_failure duplicate
expect_failure valid broken
build valid
(cd out/iso && sha256sum -c "${iso##*/}.sha256")
expect_failure broken
[[ "$(cat "${iso}.previous")" == 'older image' ]]
[[ "$(cat "${iso}.previous.1")" == 'fixture image' ]]
[[ -s "${iso}.sha256.previous.1" ]]
