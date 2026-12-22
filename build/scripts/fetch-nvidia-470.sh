#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Downloads Debian's NVIDIA 470 driver (Kepler cards) from Debian unstable
# into out/extra-debs/, verified against Debian's signed archive index, for
# the public repository (ADR-0258) and the amd64 installation medium, from
# which the installer installs it on Kepler computers (ADR-0310;
# build/live-build/nvidia-470-pool.list). Debian 13 has no 470 driver;
# unstable keeps it buildable for current kernels (-11 builds for 6.12 and 7.3,
# ADR-0938; -10 is no longer on the mirror).
# OptiX (libnvidia-tesla-470-nvoptix1, ray tracing only, nothing depends on
# it) is left out: at 107 MB it is over GitHub Pages' 100 MB file limit.
# Usage: fetch-nvidia-470.sh [VERSION]   (default 470.256.02-11)
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

version="${1:-470.256.02-11}"
dest="${OUT_DIR}/extra-debs"
install -d "${dest}"
"${REPO_ROOT}/build/scripts/container.sh" run bash -c "
    set -euo pipefail
    base=http://deb.debian.org/debian
    cd /tmp
    curl -fsS -O \${base}/dists/sid/InRelease
    gpgv --keyring /usr/share/keyrings/debian-archive-keyring.gpg InRelease
    sha=\$(sed -n '/^SHA256:/,\$p' InRelease | grep -E ' non-free/binary-amd64/Packages.xz\$' | head -n1 | awk '{print \$1}')
    curl -fsS -o Packages.xz \${base}/dists/sid/non-free/binary-amd64/Packages.xz
    echo \"\${sha}  Packages.xz\" | sha256sum -c --quiet
    xz -dc Packages.xz > Packages
    awk -v v='${version}' '
        /^Package: / { pkg = \$2 } /^Source: / { src = \$2 } /^Version: / { ver = \$2 }
        /^Filename: / { file = \$2 } /^SHA256: / { sum = \$2 }
        /^\$/ { if ((src ~ /^nvidia-graphics-drivers-tesla-470/ || pkg ~ /tesla-470/) && ver == v && pkg !~ /nvoptix/) print file, sum; pkg = src = ver = file = sum = \"\" }
    ' Packages > wanted
    [ -s wanted ] || { echo 'no packages of version ${version}' >&2; exit 1; }
    while read -r file sum; do
        name=\$(basename \"\${file}\")
        curl -fsS -o \"/src/out/extra-debs/\${name}\" \"\${base}/\${file}\"
        echo \"\${sum}  /src/out/extra-debs/\${name}\" | sha256sum -c --quiet
    done < wanted
    echo \"\$(wc -l < wanted) packages verified\"
"
