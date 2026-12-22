#!/usr/bin/env bash
# Builds the minimal WebKitGTK case of tests/webkit/wktest.c inside a Selvara
# (or Debian trixie) system, where webkit2gtk-4.1 and its development files
# are installed. Run it from this folder: ./compile.sh, then ./wktest.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
cc -O1 -g wktest.c -o wktest $(pkg-config --cflags --libs gtk+-3.0 webkit2gtk-4.1)
echo "built: $(pwd)/wktest"
