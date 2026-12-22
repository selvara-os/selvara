#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Makes the small files that tests/install-file/run.sh opens: two AppImages
# (with and without .DirIcon), a .deb, archives and a file for other kinds
# of Linux. Nothing here is a real app: the "program" inside only leaves a
# marker file in the home folder and waits.
#
# Usage: make-fixtures.sh OUTDIR     (OUTDIR must exist; needs podman and the
#                                     build image, run from anywhere)
set -euo pipefail

out="$(realpath "${1:?usage: make-fixtures.sh OUTDIR}")"
[[ -d "${out}" ]] || { echo "no such folder: ${out}" >&2; exit 1; }
here="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"

podman run --rm --security-opt label=disable --network host \
    --volume "${out}:/out" --volume "${here}:/here:ro" \
    localhost/selvara-build:trixie bash -c '
        set -euo pipefail
        apt-get update -qq >/dev/null
        apt-get install -y -qq squashfs-tools dpkg-dev gcc libc6-dev zip >/dev/null
        bash /here/fixtures-inner.sh
    '
