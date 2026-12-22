#!/bin/sh
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline contract test for the optional Google Chrome installer route.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
helper="${script_dir}/../helpers/set-browser"
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT HUP INT TERM
mkdir -p "${work}/bin"

cat > "${work}/bin/dpkg" <<'SH'
#!/bin/sh
printf '%s\n' "${FAKE_ARCH}"
SH
cat > "${work}/bin/curl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "${FAKE_LOG}/curl"
if [ "${FAKE_DOWNLOAD_STATUS:-0}" -ne 0 ]; then exit "${FAKE_DOWNLOAD_STATUS}"; fi
while [ "$#" -gt 0 ]; do
    if [ "$1" = --output ]; then shift; : > "$1"; fi
    shift
done
SH
cat > "${work}/bin/chroot" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "${FAKE_LOG}/chroot"
exit "${FAKE_INSTALL_STATUS:-0}"
SH
chmod +x "${work}/bin/dpkg" "${work}/bin/curl" "${work}/bin/chroot"

fail() { echo "FAIL: $*" >&2; exit 1; }
run_case() {
    case_name=$1
    arch=$2
    download_status=$3
    install_status=$4
    expected_default=$5
    root="${work}/${case_name}/target"
    log="${work}/${case_name}/log"
    mkdir -p "${root}/tmp" "${log}"
    FAKE_ARCH=${arch} FAKE_DOWNLOAD_STATUS=${download_status} FAKE_INSTALL_STATUS=${install_status} FAKE_LOG=${log} \
        PATH="${work}/bin:${PATH}" "${helper}" "${root}" google-chrome >/dev/null 2>&1 || fail "${case_name}: helper returned failure"
    grep -Fq "${expected_default}.desktop" "${root}/etc/xdg/mimeapps.list" || fail "${case_name}: wrong default browser"
}

run_case amd64-ok amd64 0 0 google-chrome
grep -Fq 'https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb' "${work}/amd64-ok/log/curl" || fail "amd64: wrong official package URL"
grep -Fq 'apt-get install --yes /tmp/google-chrome-stable_current_amd64.deb' "${work}/amd64-ok/log/chroot" || fail "amd64: did not install the selected local package"
[ ! -e "${work}/amd64-ok/target/tmp/google-chrome-stable_current_amd64.deb" ] || fail "amd64: temporary package was not removed"

run_case arm64-ok arm64 0 0 google-chrome
grep -Fq 'google-chrome-stable_current_arm64.deb' "${work}/arm64-ok/log/curl" || fail "arm64: wrong package architecture"

run_case unsupported i386 0 0 io.gitlab.librewolf-community
[ ! -e "${work}/unsupported/log/curl" ] || fail "unsupported architecture attempted a download"

run_case download-failure amd64 22 0 io.gitlab.librewolf-community
[ ! -e "${work}/download-failure/log/chroot" ] || fail "download failure attempted installation"

run_case install-failure amd64 0 42 io.gitlab.librewolf-community
echo "Google Chrome selection contract tests passed"
