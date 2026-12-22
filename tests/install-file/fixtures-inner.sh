#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of make-fixtures.sh that runs in the container.
set -euo pipefail
work="$(mktemp -d)"
cd "${work}"

# The "program": leaves ~/ran-NAME.txt and waits.
cat > run.c <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char **argv)
{
    const char *home = getenv("HOME");
    const char *base = strrchr(argv[0], '/');
    char path[512];
    snprintf(path, sizeof path, "%s/ran-%s.txt", home ? home : "/tmp", base ? base + 1 : argv[0]);
    FILE *f = fopen(path, "w");
    if (f) {
        fputs("ran\n", f);
        fclose(f);
    }
    sleep(25);
    return 0;
}
C
gcc -O1 -static -o runtime run.c

# A coloured square, as a PNG, with nothing but the standard library.
png() { # file size r g b
    python3 - "$@" <<'P'
import struct, sys, zlib
f, n, r, g, b = sys.argv[1], int(sys.argv[2]), *map(int, sys.argv[3:6])
rows = b"".join(b"\x00" + bytes([r, g, b, 255]) * n for _ in range(n))
def chunk(t, d):
    c = struct.pack(">I", len(d)) + t + d
    return c + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
open(f, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", n, n, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))
P
}

appimage() { # name outfile withDirIcon
    local name="$1" file="$2" dirIcon="$3" dir="AppDir-${1}"
    rm -rf "${dir}"
    mkdir -p "${dir}/usr/bin"
    cp runtime "${dir}/usr/bin/${name}"
    printf '#!/bin/sh\nexec "$(dirname "$0")/usr/bin/%s" "$@"\n' "${name}" > "${dir}/AppRun"
    chmod +x "${dir}/AppRun"
    printf '[Desktop Entry]\nType=Application\nName=%s App\nComment=A test app with a made-up purpose\nExec=%s\nIcon=%s\nCategories=Utility;\nX-AppImage-Version=2.3\n' "${name^}" "${name}" "${name}" > "${dir}/${name}.desktop"
    if [[ "${dirIcon}" == yes ]]; then
        png "${dir}/${name}.png" 128 200 40 40
        ln -s "${name}.png" "${dir}/.DirIcon"
    else
        mkdir -p "${dir}/usr/share/icons/hicolor/256x256/apps"
        png "${dir}/usr/share/icons/hicolor/256x256/apps/${name}.png" 256 40 90 200
    fi
    mksquashfs "${dir}" "${name}.sqfs" -noappend -quiet >/dev/null
    # The runtime is an ELF file with the AppImage marker at byte 8.
    cp runtime "${file}"
    printf 'AI\x02' | dd of="${file}" bs=1 seek=8 conv=notrunc status=none
    cat "${name}.sqfs" >> "${file}"
    chmod 644 "${file}"
}

appimage hello "/out/Hello-1.0-x86_64.AppImage" yes
appimage nodir "/out/Nodir-2.3.AppImage" no

# A .deb that only adds one script and a menu entry.
rm -rf deb && mkdir -p deb/DEBIAN deb/usr/bin deb/usr/share/applications
cat > deb/DEBIAN/control <<'C'
Package: selvara-test-hello
Version: 1.0
Architecture: all
Maintainer: Test <test@example.invalid>
Description: Test app for the install-file check
 A small app that only exists for a test.
C
cp runtime deb/usr/bin/selvara-test-hello
printf '[Desktop Entry]\nType=Application\nName=Hello Deb\nExec=selvara-test-hello\nIcon=utilities-terminal\nCategories=Utility;\n' > deb/usr/share/applications/selvara-test-hello.desktop
dpkg-deb --root-owner-group --build deb "/out/selvara-test-hello_1.0_all.deb" >/dev/null

# Another processor.
sed -i 's/Architecture: all/Architecture: arm64/; s/selvara-test-hello/selvara-test-arm/; s/Version: 1.0/Version: 2.0/' deb/DEBIAN/control
dpkg-deb --root-owner-group --build deb "/out/selvara-test-arm_2.0_arm64.deb" >/dev/null

# Archives.
rm -rf coolapp-1.2 && mkdir coolapp-1.2
cp runtime coolapp-1.2/coolapp
png coolapp-1.2/icon.png 128 40 160 80
printf 'readme\n' > coolapp-1.2/README.txt
tar -C . -czf "/out/coolapp-1.2.tar.gz" coolapp-1.2
rm -rf srcproj-0.3 && mkdir srcproj-0.3
cp run.c srcproj-0.3/main.c
printf 'all:\n\tgcc -o srcproj main.c\n' > srcproj-0.3/Makefile
tar -C . -cJf "/out/srcproj-0.3.tar.xz" srcproj-0.3
rm -rf docs && mkdir docs && printf 'one\n' > docs/a.txt && printf 'two\n' > docs/b.txt
(cd docs && zip -q -X "/out/papers.zip" a.txt b.txt)
rm -rf ready && mkdir ready && cp runtime ready/readyapp && chmod +x ready/readyapp && png ready/readyapp.png 96 120 60 180
(cd ready && zip -q "/out/readyapp.zip" readyapp readyapp.png)

# Made for other kinds of Linux.
printf '\xed\xab\xee\xdb\x03\x00\x00\x00fake rpm for a test\n' > /out/oddtool-3.1-1.x86_64.rpm

chown -R "$(stat -c %u /out):$(stat -c %g /out)" /out
ls -la /out
