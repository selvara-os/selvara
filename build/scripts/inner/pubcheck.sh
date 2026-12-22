#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container (started by build/scripts/pubcheck.sh).
# For every supported previous release and every suite of the candidate it
# builds an apt root from the captured dpkg state of that release, points it
# at the candidate repository, and simulates apt-get full-upgrade.
#
# Environment (all set by pubcheck.sh):
#   PC_ID         the distribution id (selvara)
#   PC_MODE       site (a signed update site tree) or debs (a folder of .deb files)
#   PC_CAND       the candidate: the site tree or the folder of .deb files
#   PC_KEY        the public key that signs a site
#   PC_RELEASES   releases to start from, space separated
#   PC_WORK       the work and fixtures folder (out/pubcheck)
#   PC_REPORT     where the per-run files go
set -uo pipefail

: "${PC_ID:?}" "${PC_MODE:?}" "${PC_CAND:?}" "${PC_RELEASES:?}" "${PC_WORK:?}" "${PC_REPORT:?}"
FIX="${PC_WORK}/fixtures"
ROOTS="${PC_WORK}/roots"
LISTS="${PC_WORK}/lists"
THIRD="${PC_WORK}/thirdparty"
KEYRING=/usr/share/keyrings/debian-archive-keyring.pgp
install -d "${ROOTS}" "${LISTS}/partial" "${PC_REPORT}"

# A repository built for another distribution, the way a tester had one:
# an Ubuntu jammy folder with a package that wants the C library and OpenSSL.
make_thirdparty() {
    local pkg
    rm -rf "${THIRD}"
    install -d "${THIRD}" "${PC_WORK}/tp-build/fdm/DEBIAN"
    pkg="${PC_WORK}/tp-build/fdm"
    cat > "${pkg}/DEBIAN/control" <<CTL
Package: freedownloadmanager
Version: 6.0-1
Architecture: amd64
Maintainer: Third Party <nobody@example.invalid>
Depends: libc6 (>= 2.35), libssl3t64 (>= 3.0.0), libstdc++6 (>= 12)
Description: Download manager built for another distribution
 Test package of the pubcheck third-party repository.
CTL
    dpkg-deb --root-owner-group -b "${pkg}" "${THIRD}/freedownloadmanager_6.0-1_amd64.deb" >/dev/null
    (
        cd "${THIRD}" || exit 1
        apt-ftparchive packages . > Packages
        apt-ftparchive -o APT::FTPArchive::Release::Origin=Ubuntu -o APT::FTPArchive::Release::Label=Ubuntu \
            -o APT::FTPArchive::Release::Suite=jammy -o APT::FTPArchive::Release::Codename=jammy release . > Release
    )
}

# A package installed by hand with dpkg -i, the way a tester does with a
# downloaded .deb: it is in no repository, so apt can only keep it, and it
# depends on common libraries that a Debian update may replace. The stand-in
# of the manual installs of a release (the captured status lists the packages
# but not where they came from). Its stanza goes into the dpkg status of every
# root (add_manual_install).
MANUAL_PKG=pubcheck-localtool
make_manual() {
    local pkg="${PC_WORK}/tp-build/localtool"
    rm -rf "${pkg}" "${PC_WORK}/manual"
    install -d "${pkg}/DEBIAN" "${PC_WORK}/manual"
    cat > "${pkg}/DEBIAN/control" <<CTL
Package: ${MANUAL_PKG}
Version: 1.0-1
Architecture: amd64
Maintainer: Somebody Else <nobody@example.invalid>
Section: misc
Priority: optional
Depends: libc6 (>= 2.34), libssl3t64 (>= 3.0.0), libcurl4t64 (>= 8.0.0), zlib1g (>= 1:1.2.0), libstdc++6 (>= 12)
Description: Program installed by hand from a downloaded .deb file
 Test package of the pubcheck manual installs: it is in no repository.
CTL
    dpkg-deb --root-owner-group -b "${pkg}" "${PC_WORK}/manual/${MANUAL_PKG}_1.0-1_amd64.deb" >/dev/null
}

# add_manual_install ROOT: records the manual install as installed, as dpkg
# would after dpkg -i (its control fields plus the status line).
add_manual_install() {
    local root="$1"
    {
        printf '\nPackage: %s\nStatus: install ok installed\n' "${MANUAL_PKG}"
        dpkg-deb -f "${PC_WORK}/manual/${MANUAL_PKG}_1.0-1_amd64.deb" | grep -v '^Package:'
    } >> "${root}/var/lib/dpkg/status"
}

# add_steam ROOT LOG: records Debian's Steam as installed on the system of
# ROOT, with everything it needs: steam-installer from trixie contrib (the
# 32-bit libraries come with steam-libs-i386, from main), exactly the
# dependencies the archive has for it. They are found by asking apt what
# installing steam-installer would add (on top of what the release has), and
# each package is written to the dpkg status as installed from its entry in
# the package index, with its real Depends, Pre-Depends, Conflicts, Breaks and
# Provides. Packages the release already has are left as they are. The extended
# states mark the libraries as automatically installed, as apt does.
# Returns 1 when apt cannot install Steam on that system at all.
# TODO(verify): Valve's own steam-launcher (store.steampowered.com) is another
# package that conflicts with steam-installer; its dependencies could not be
# read without the network to Valve or a VM that has it. Debian's package is
# the one built from the same sources and the closest that can be checked here.
add_steam() {
    local root="$1" log="$2" specs
    local -a opts specs_list
    mapfile -t opts < <(apt_opts "${root}")
    LC_ALL=C apt-get "${opts[@]}" -s install steam-installer > "${log}" 2>&1 || return 1
    # "Inst name[:arch] (version origin [arch])" is a new package; an upgrade of
    # an installed one has "[old]" before the bracket and is not recorded.
    specs="$(sed -nE 's/^Inst ([^ ]+) \(([^ ]+) .*/\1 \2/p' "${log}" | awk '{n=$1; if (n !~ /:/) n=n ":amd64"; print n "=" $2}')"
    [[ -n "${specs}" ]] || return 1
    mapfile -t specs_list <<< "${specs}"
    apt-cache "${opts[@]}" show --no-all-versions "${specs_list[@]}" | awk '
        BEGIN { RS = ""; FS = "\n"; keep = "^(Package|Source|Version|Architecture|Maintainer|Installed-Size|Section|Priority|Essential|Multi-Arch|Depends|Pre-Depends|Conflicts|Breaks|Provides|Replaces):" }
        {
            printf "\nPackage: %s\nStatus: install ok installed\n", substr($1, 10)
            on = 0
            for (i = 2; i <= NF; i++) {
                if ($i ~ /^Description:/) { print $i; on = 0 }
                else if ($i ~ /^[A-Za-z]/) { on = ($i ~ keep); if (on) print $i }
                else if (on) print $i
            }
        }' >> "${root}/var/lib/dpkg/status"
    sed -nE 's/^Inst ([^ ]+) \(([^ ]+) .*/\1/p' "${log}" | grep -v '^steam-installer' | awk -F: '
        { arch = ($2 == "" ? "amd64" : $2); printf "Package: %s\nArchitecture: %s\nAuto-Installed: 1\n\n", $1, arch }' \
        >> "${root}/var/lib/apt/extended_states"
}

# Candidate suites: the suites of a site that carry packages, or one suite
# made from a folder of .deb files.
candidate_suites() {
    local dir suite
    if [[ "${PC_MODE}" == debs ]]; then
        printf 'pubcheck\n'
        return
    fi
    for dir in "${PC_CAND}"/dists/*/; do
        suite="$(basename "${dir}")"
        if grep -q '^Package:' "${dir}"main/binary-amd64/Packages 2>/dev/null; then
            printf '%s\n' "${suite}"
        fi
    done
}

make_debs_repo() {
    local repo="${PC_WORK}/debs-repo"
    rm -rf "${repo}"
    install -d "${repo}"
    cp "${PC_CAND}"/*.deb "${repo}/"
    (cd "${repo}" && apt-ftparchive packages . > Packages && apt-ftparchive release . > Release)
}

# make_root RELEASE SUITE: the apt root of a system of RELEASE that follows
# the candidate's SUITE.
make_root() {
    local release="$1" suite="$2" root="$3" src
    src="${FIX}/${release}"
    rm -rf "${root}"
    install -d "${root}/var/lib/dpkg" "${root}/var/lib/apt" "${root}/var/cache/apt/archives/partial"
    cp "${src}/status" "${root}/var/lib/dpkg/status"
    cp "${src}/extended_states" "${root}/var/lib/apt/extended_states"
    : > "${root}/var/lib/dpkg/available"
    ln -s "${LISTS}" "${root}/var/lib/apt/lists"
    tar -xf "${src}/etc-apt.tar" -C "${root}"
    # The system's own pointer at our site is replaced by the candidate.
    local f
    for f in "${root}"/etc/apt/sources.list.d/*; do
        [[ -e "${f}" ]] || continue
        if grep -qiE "${PC_ID}|selvaraos" "${f}"; then rm -f "${f}"; fi
    done
    if [[ "${PC_MODE}" == site ]]; then
        cat > "${root}/etc/apt/sources.list.d/pubcheck-candidate.sources" <<SRC
Types: deb
URIs: file://${PC_CAND}
Suites: ${suite}
Components: main
Signed-By: ${PC_KEY}
SRC
    else
        cat > "${root}/etc/apt/sources.list.d/pubcheck-candidate.sources" <<SRC
Types: deb
URIs: file://${PC_WORK}/debs-repo
Suites: ./
Trusted: yes
SRC
    fi
    # The third-party repository of another distribution.
    cat > "${root}/etc/apt/sources.list.d/pubcheck-thirdparty.sources" <<SRC
Types: deb
URIs: file://${THIRD}
Suites: ./
Trusted: yes
SRC
    # Non-free and contrib, where Steam's libraries come from, when the
    # system does not already have them.
    if ! grep -rqs 'non-free ' "${root}/etc/apt/sources.list.d" "${root}/etc/apt/sources.list"; then
        cat > "${root}/etc/apt/sources.list.d/pubcheck-nonfree.sources" <<SRC
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie
Components: contrib non-free non-free-firmware
Signed-By: ${KEYRING}
SRC
    fi
    add_manual_install "${root}"
}

apt_opts() { # apt_opts ROOT
    printf '%s\n' -o "Dir=$1" -o "Dir::State::status=$1/var/lib/dpkg/status" \
        -o APT::Architecture=amd64 -o "APT::Architectures::=amd64" -o "APT::Architectures::=i386" \
        -o APT::Sandbox::User=root -o Debug::NoLocking=1 -o Acquire::Languages=none \
        -o "Dir::Etc::main=$1/etc/apt/apt.conf" -o "Dir::Etc::parts=$1/etc/apt/apt.conf.d"
}

fail=0
summary="${PC_REPORT}/summary.txt"
: > "${summary}"
[[ "${PC_MODE}" != debs ]] || make_debs_repo
make_thirdparty
make_manual
mapfile -t suites < <(candidate_suites)
(( ${#suites[@]} > 0 )) || { echo "pubcheck: the candidate has no suite with packages" | tee -a "${summary}"; exit 2; }

for release in ${PC_RELEASES}; do
    for suite in "${suites[@]}"; do
        id="${release}-${suite}"
        root="${ROOTS}/${id}"
        out="${PC_REPORT}/${id}"
        make_root "${release}" "${suite}" "${root}"
        mapfile -t opts < <(apt_opts "${root}")
        if ! apt-get "${opts[@]}" update > "${out}.update.txt" 2>&1; then
            printf 'FAIL %s: apt-get update did not work (%s)\n' "${id}" "${out}.update.txt" | tee -a "${summary}"
            tail -n 5 "${out}.update.txt" | sed 's/^/    /' | tee -a "${summary}"
            fail=1
            continue
        fi
        # Steam is added now: apt needs the package indexes to name what it needs.
        if ! add_steam "${root}" "${out}.steam.txt"; then
            printf 'FAIL %s: Debian'"'"'s Steam (steam-installer) cannot be installed on this system (%s)\n' "${id}" "${out}.steam.txt" | tee -a "${summary}"
            tail -n 5 "${out}.steam.txt" | sed 's/^/    /' | tee -a "${summary}"
            fail=1
            continue
        fi
        LC_ALL=C apt-get "${opts[@]}" -s full-upgrade > "${out}.sim.txt" 2>&1
        status=$?
        problems=()
        while IFS= read -r line; do
            problems+=("own, Steam or manually installed package removed: ${line}")
        done < <(grep -E "^Remv (${PC_ID}-|steam-|${MANUAL_PKG} )" "${out}.sim.txt" | cut -d' ' -f2-3)
        if (( status != 0 )) || grep -qE '^E: |unmet dependencies|^Broken ' "${out}.sim.txt"; then
            problems+=("unmet dependencies or apt error (exit ${status})")
            while IFS= read -r line; do problems+=("    ${line}"); done \
                < <(grep -E '^E: |^Broken |^ +[A-Za-z0-9.+-]+ : |unmet' "${out}.sim.txt" | head -n 12)
        fi
        if ! grep -q "^Inst ${PC_ID}-\|^Conf ${PC_ID}-\|^Calculating upgrade" "${out}.sim.txt"; then
            problems+=("the simulation did not run to the end")
        fi
        others="$(grep -c '^Remv ' "${out}.sim.txt" || true)"
        upg="$(grep -c '^Inst ' "${out}.sim.txt" || true)"
        if (( ${#problems[@]} > 0 )); then
            printf 'FAIL %s: %s installed, %s removed\n' "${id}" "${upg}" "${others}" | tee -a "${summary}"
            printf '    %s\n' "${problems[@]}" | tee -a "${summary}"
            fail=1
        else
            printf 'PASS %s: %s installed or upgraded, %s removed, no unmet dependency, no %s package removed\n' \
                "${id}" "${upg}" "${others}" "${PC_ID}" | tee -a "${summary}"
        fi
        if (( others > 0 )) && (( ${#problems[@]} == 0 )); then
            grep '^Remv ' "${out}.sim.txt" | cut -d' ' -f2-3 | sed 's/^/    note, removed: /' | tee -a "${summary}"
        fi
    done
done
exit "${fail}"
