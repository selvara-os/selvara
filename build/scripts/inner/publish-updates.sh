#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container (ADR-0420, ADR-0441). From the builds kept
# in UPDATES_STATE_DIR/builds/<channel>/<stamp>/ it makes the signed APT tree
# of the three suites with the release key in RELEASE_GNUPGHOME, checks
# it, and packs it as UPDATES_STATE_DIR/release/site.tar.gz with its
# SHA-256. Started by build/scripts/publish-updates.sh.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
load_config

: "${RELEASE_GNUPGHOME:?RELEASE_GNUPGHOME must point to the release key}"
: "${UPDATES_STATE_DIR:?UPDATES_STATE_DIR is not set}"
: "${UPDATES_CODENAME:?UPDATES_CODENAME is not set}"
: "${UPDATES_MAX_SITE_BYTES:?}" "${UPDATES_MAX_FILE_BYTES:?}"
export GNUPGHOME="${RELEASE_GNUPGHOME}"

keyring_name="${DISTRO_ID}-archive-keyring"
shipped="${REPO_ROOT}/build/keys/${keyring_name}.pgp"
[[ -r "${shipped}" ]] || die "no shipped key ${shipped}"
release_fpr="$(gpg --batch --show-keys --with-colons "${shipped}" | awk -F: '$1 == "pub" { p = 1; next } p && $1 == "fpr" { print $10; exit }')"
[[ -n "${release_fpr}" ]] || die "cannot read the fingerprint of ${shipped}"

# A test site (UPDATES_SIGNING=test, ADR-0723) is signed with the test key
# and checked against it; the release key may never sign one.
if [[ "${UPDATES_SIGNING:-release}" == test ]]; then
    shipped="${UPDATES_TEST_KEY:?UPDATES_TEST_KEY: the public test key}"
    [[ -r "${shipped}" ]] || die "no test key ${shipped}"
fi

# Only the key that ${DISTRO_ID}-base ships (or, for a test site, the test
# key) may sign the tree.
shipped_fpr="$(gpg --batch --show-keys --with-colons "${shipped}" | awk -F: '$1 == "pub" { p = 1; next } p && $1 == "fpr" { print $10; exit }')"
[[ -n "${shipped_fpr}" ]] || die "cannot read the fingerprint of ${shipped}"
if [[ "${UPDATES_SIGNING:-release}" == test && "${shipped_fpr}" == "${release_fpr}" ]]; then
    die "refusing to sign a test site with the release key"
fi
mapfile -t secret_fprs < <(gpg --batch --list-secret-keys --with-colons | awk -F: '$1 == "sec" { s = 1; next } s && $1 == "fpr" { print $10; s = 0 }')
found=""
for candidate in "${secret_fprs[@]}"; do
    [[ "${candidate}" == "${shipped_fpr}" ]] && found=1
done
if [[ -z "${found}" ]]; then
    die "refusing to sign: the key in the release key directory (${secret_fprs[*]:-none}) is not the key ${DISTRO_ID}-base ships (${shipped_fpr})"
fi
fpr="${shipped_fpr}"

channels=(stable beta nightly)
declare -A suite=([stable]=stable [beta]="${UPDATES_CODENAME}-beta" [nightly]="${UPDATES_CODENAME}-nightly")
declare -A newest

for channel in "${channels[@]}"; do
    dir="${UPDATES_STATE_DIR}/builds/${channel}"
    last=""
    if [[ -d "${dir}" ]]; then
        last="$(find "${dir}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | tail -n1)"
    fi
    # Only nightly must have a build: beta and stable stay empty (and
    # hidden in Settings) until their first release (Davide, 15 Nov).
    if [[ -z "${last}" && "${channel}" == nightly ]]; then
        die "no build of ${suite[${channel}]}: add one with publish-updates.sh add ${channel}"
    fi
    newest[${channel}]="${last:+${dir}/${last}}"
done

# One version of a package and architecture per build.
package_key() {
    printf '%s/%s\n' "$(dpkg-deb -f "$1" Package)" "$(dpkg-deb -f "$1" Architecture)"
}
for channel in "${channels[@]}"; do
    [[ -n "${newest[${channel}]}" ]] || continue
    duplicates="$(for deb in "${newest[${channel}]}"/*.deb; do package_key "${deb}"; done | sort | uniq -d)"
    [[ -z "${duplicates}" ]] || die "${suite[${channel}]}: more than one version of ${duplicates}"
done

# A tester on nightly must receive nightly: a package of the nightly suite
# older than the beta's would be ignored by APT.
if [[ -n "${newest[nightly]}" && -n "${newest[beta]}" ]]; then
    declare -A beta_version
    for deb in "${newest[beta]}"/*.deb; do
        beta_version["$(package_key "${deb}")"]="$(dpkg-deb -f "${deb}" Version)"
    done
    for deb in "${newest[nightly]}"/*.deb; do
        key="$(package_key "${deb}")"
        version="$(dpkg-deb -f "${deb}" Version)"
        if [[ -n "${beta_version[${key}]:-}" ]] && dpkg --compare-versions "${version}" lt "${beta_version[${key}]}"; then
            die "nightly ${key} ${version} is older than the beta's ${beta_version[${key}]}"
        fi
    done
fi

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
site="${work}/site"
install -d "${site}/conf"
for channel in "${channels[@]}"; do
    cat >> "${site}/conf/distributions" <<CONF
Origin: ${DISTRO_NAME}
Label: ${DISTRO_NAME}
Suite: ${suite[${channel}]}
Codename: ${suite[${channel}]}
Architectures: amd64 arm64
Components: main
Description: ${DISTRO_NAME} packages, channel ${channel}
SignWith: ${fpr}

CONF
done
printf 'outdir %s\n' "${site}" > "${site}/conf/options"

for channel in "${channels[@]}"; do
    if [[ -z "${newest[${channel}]}" ]]; then
        reprepro --basedir "${site}" export "${suite[${channel}]}"
        continue
    fi
    reprepro --basedir "${site}" includedeb "${suite[${channel}]}" "${newest[${channel}]}"/*.deb
done
rm -rf "${site}/conf" "${site}/db"

# The name and short notes of each suite's newest build (publish-updates.sh
# add wrote them), next to InRelease with a detached signature of the same
# key: Software Update reads them after apt's own refresh, from the same
# site, and believes them only when the signature verifies (Nightly 3
# Block 0 item 7).
for channel in "${channels[@]}"; do
    [[ -n "${newest[${channel}]}" && -s "${newest[${channel}]}/release.json" ]] || continue
    dist="${site}/dists/${suite[${channel}]}"
    cp "${newest[${channel}]}/release.json" "${dist}/release.json"
    gpg --batch --yes --local-user "${fpr}" --detach-sign -o "${dist}/release.json.gpg" "${dist}/release.json"
done

gpg --batch --export --export-options export-minimal "${fpr}" > "${site}/${keyring_name}.pgp"
gpg --batch --armor --export "${fpr}" > "${site}/${keyring_name}.asc"
cmp -s "${site}/${keyring_name}.pgp" "${shipped}" || die "the exported key differs from ${shipped}"

cat > "${site}/index.html" <<HTML
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>${DISTRO_NAME} updates</title></head>
<body>
<h1>${DISTRO_NAME} updates</h1>
<p>The signed update repository of ${DISTRO_NAME}: only the system's own parts,
in three channels (${suite[stable]}, ${suite[beta]}, ${suite[nightly]}). Installed systems
already use it. Signing key fingerprint: <code>${fpr}</code>
(<a href="${keyring_name}.asc">public key</a>).</p>
</body>
</html>
HTML

# Checks: every suite is signed by the shipped key, none expires.
for channel in "${channels[@]}"; do
    dist="${site}/dists/${suite[${channel}]}"
    [[ -s "${dist}/InRelease" && -s "${dist}/Release" && -s "${dist}/Release.gpg" ]] \
        || die "${suite[${channel}]}: InRelease, Release or Release.gpg is missing"
    gpgv --keyring "${shipped}" "${dist}/InRelease" 2>/dev/null || die "${suite[${channel}]}: InRelease does not verify with the shipped key"
    gpgv --keyring "${shipped}" "${dist}/Release.gpg" "${dist}/Release" 2>/dev/null || die "${suite[${channel}]}: Release.gpg does not verify with the shipped key"
    if [[ -e "${dist}/release.json" ]]; then
        gpgv --keyring "${shipped}" "${dist}/release.json.gpg" "${dist}/release.json" 2>/dev/null \
            || die "${suite[${channel}]}: release.json.gpg does not verify with the shipped key"
    fi
    if grep -q '^Valid-Until:' "${dist}/Release"; then
        die "${suite[${channel}]}: Valid-Until is set; the signing happens by hand, so an expiry would break every update (ADR-0441)"
    fi
done

too_big="$(find "${site}" -type f -size "+${UPDATES_MAX_FILE_BYTES}c" -printf '%s %P\n')"
[[ -z "${too_big}" ]] || die "files over ${UPDATES_MAX_FILE_BYTES} bytes, which GitHub Pages cannot serve well: ${too_big}"
total="$(du -sb "${site}" | cut -f1)"
(( total <= UPDATES_MAX_SITE_BYTES )) || die "the site is ${total} bytes, over the limit of ${UPDATES_MAX_SITE_BYTES}"

out="${UPDATES_STATE_DIR}/release"
install -d "${out}"
rm -f "${out}/site.tar.gz" "${out}/site.tar.gz.sha256"
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -C "${site}" -cf - . | gzip -n -9 > "${out}/site.tar.gz"
(cd "${out}" && sha256sum site.tar.gz > site.tar.gz.sha256)
log "site ${total} bytes, signed by ${fpr}: $(cat "${out}/site.tar.gz.sha256")"
