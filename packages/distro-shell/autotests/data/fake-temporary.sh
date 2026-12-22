#!/bin/sh
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# A stand-in for the Temporary program (ADR-0929) for fileshelftest: the same
# JSON for add and remove, working in the folder it sits in.
here="$(dirname "$0")"
command="$1"
shift
mkdir -p "$here/Temporary"
case "$command" in
add)
    file="$1"
    name="$(basename "$file")"
    case "$name" in
    bad*)
        printf '{"added": [], "failed": [{"source": "%s", "error": "There is not enough free space."}]}\n' "$file"
        exit 1
        ;;
    esac
    cp "$file" "$here/Temporary/$name"
    printf '{"added": [{"id": "id-%s", "source": "%s", "path": "%s/Temporary/%s"}], "failed": []}\n' "$name" "$file" "$here" "$name"
    ;;
remove)
    for id in "$@"; do
        echo "$id" >> "$here/removed.log"
        rm -f "$here/Temporary/${id#id-}"
    done
    printf '{"results": []}\n'
    ;;
esac
