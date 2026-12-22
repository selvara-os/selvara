#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the public APT repository in out/apt-public/ (ADR-0202): only our
# packages, suite DISTRO_REPO_SUITE, signed with the release key whose
# GNUPGHOME is given in RELEASE_GNUPGHOME. Runs inside the build container.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
load_config

: "${RELEASE_GNUPGHOME:?RELEASE_GNUPGHOME must point to the release key}"
export GNUPGHOME="${RELEASE_GNUPGHOME}"
fpr="$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ -n "${fpr}" ]] || die "no release signing key in ${RELEASE_GNUPGHOME}"

repo="${OUT_DIR}/apt-public"
shopt -s nullglob
changes=("${OUT_DIR}"/packages/*/*.changes)
(( ${#changes[@]} > 0 )) || die "no built packages in ${OUT_DIR}/packages: run 'make packages'"

rm -rf "${repo}"
install -d "${repo}/conf"
cat > "${repo}/conf/distributions" <<CONF
Origin: ${DISTRO_NAME}
Label: ${DISTRO_NAME}
Suite: ${DISTRO_REPO_SUITE}
Codename: ${DISTRO_REPO_SUITE}
Architectures: amd64 arm64
Components: main
Description: ${DISTRO_NAME} ${DISTRO_CHANNEL_NAME} packages
SignWith: ${fpr}
CONF
cat > "${repo}/conf/options" <<CONF
outdir ${repo}
CONF

# Binary packages only, without debug symbols: GitHub Pages refuses files
# over 100 MB (the artwork source), and the corresponding source is the
# public git repository at the release tag.
debs=()
for file in "${changes[@]}"; do
    while read -r deb; do
        [[ "${deb}" == *-dbgsym_* ]] || debs+=("$(dirname "${file}")/${deb}")
    done < <(awk '/^Files:/ { files = 1; next } /^[^ ]/ { files = 0 } files && $5 ~ /\.deb$/ { print $5 }' "${file}")
done
(( ${#debs[@]} > 0 )) || die "no binary packages listed in the .changes files"
# Third-party packages published unchanged (ADR-0258): the NVIDIA 470
# driver for Kepler cards, from Debian unstable, which Debian 13 lacks.
# out/extra-debs/ holds them after verification against Debian's signed
# index (build/scripts/fetch-nvidia-470.sh).
shopt -s nullglob
for deb in "${OUT_DIR}"/extra-debs/*.deb; do
    debs+=("${deb}")
done
reprepro --basedir "${repo}" includedeb "${DISTRO_REPO_SUITE}" "${debs[@]}"

rm -rf "${repo}/conf" "${repo}/db"
gpg --batch --export --export-options export-minimal "${fpr}" > "${repo}/${DISTRO_ID}-archive-keyring.pgp"
gpg --batch --armor --export "${fpr}" > "${repo}/${DISTRO_ID}-archive-keyring.asc"
touch "${repo}/.nojekyll"
cat > "${repo}/index.html" <<HTML
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>${DISTRO_NAME} APT repository</title></head>
<body>
<h1>${DISTRO_NAME} APT repository</h1>
<p>Packages of ${DISTRO_NAME}, suite <code>${DISTRO_REPO_SUITE}</code>. Installed
systems already use it. Signing key fingerprint: <code>${fpr}</code>
(<a href="${DISTRO_ID}-archive-keyring.asc">public key</a>).</p>
</body>
</html>
HTML
log "public repository ready in ${repo} (signed by ${fpr})"
