#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container. Rebuilds out/repo/ with reprepro from every
# .changes file in out/packages/ and signs it with the development key.
set -euo pipefail

# shellcheck source=../lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
load_config

repo="${OUT_DIR}/repo"
fpr="$("${REPO_ROOT}/build/scripts/inner/devkey.sh" ensure | tail -n1)"

shopt -s nullglob
changes=("${OUT_DIR}"/packages/*/*.changes)
(( ${#changes[@]} > 0 )) || die "no built packages in ${OUT_DIR}/packages: run 'make packages'"

rm -rf "${repo}"
install -d "${repo}/conf"
cat > "${repo}/conf/distributions" <<CONF
Origin: ${DISTRO_NAME}
Label: ${DISTRO_NAME}
Codename: ${DEBIAN_SUITE}
Architectures: amd64 arm64 source
Components: main
Description: ${DISTRO_NAME} development package repository
SignWith: ${fpr}
CONF

for file in "${changes[@]}"; do
    log "including $(basename "${file}")"
    reprepro --basedir "${repo}" include "${DEBIAN_SUITE}" "${file}"
done

"${REPO_ROOT}/build/scripts/inner/devkey.sh" export "${repo}"
reprepro --basedir "${repo}" list "${DEBIAN_SUITE}"
