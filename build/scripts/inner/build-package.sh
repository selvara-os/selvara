#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container. Builds one rendered source tree.
# Usage: build-package.sh SOURCE_TREE RESULT_DIR
set -euo pipefail

source_tree="${1:?usage: build-package.sh SOURCE_TREE RESULT_DIR}"
result_dir="${2:?usage: build-package.sh SOURCE_TREE RESULT_DIR}"

workdir="$(mktemp -d)"
trap 'rm -rf "${workdir}"' EXIT

cd "${source_tree}"
name="$(dpkg-parsechangelog -S Source)"
version="$(dpkg-parsechangelog -S Version)"
cp -a "${source_tree}" "${workdir}/${name}-${version}"
cd "${workdir}/${name}-${version}"

apt-get update -q
apt-get build-dep -y --no-install-recommends ./

# Package builds share the desktop. Keep each serialized build at six jobs so
# compiler and test subprocesses inherit the same cap from dpkg-buildpackage.
dpkg-buildpackage --build=full --jobs=6 -us -uc

changes="$(find "${workdir}" -maxdepth 1 -name "${name}_${version}_*.changes" | head -n1)"
[[ -n "${changes}" ]] || { echo "no .changes file produced" >&2; exit 1; }
install -d "${result_dir}"
dcmd cp "${changes}" "${result_dir}/"
