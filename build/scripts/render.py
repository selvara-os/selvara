#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Render a package source tree with branding substitutions.

Usage: render.py SOURCE_DIR DEST_DIR

Copies SOURCE_DIR to DEST_DIR. In every UTF-8 text file, and in every file
or directory name, tokens of the form @NAME@ are replaced with the value of
the environment variable NAME, for the variables listed in ALLOWED_PREFIXES.
An @NAME@ token whose variable is not set is an error, so a typo in a
template fails the build instead of shipping a literal token. Empty values
are allowed and substitute to an empty string. File modes are preserved.
"""

import os
import re
import shutil
import sys

ALLOWED_PREFIXES = ("DISTRO_", "DEBIAN_")
TOKEN = re.compile(r"@((?:%s)[A-Z0-9_]*)@" % "|".join(ALLOWED_PREFIXES))


def substitute(text, where):
    def replace(match):
        name = match.group(1)
        if name not in os.environ:
            raise KeyError("%s: unknown token @%s@" % (where, name))
        return os.environ[name]

    return TOKEN.sub(replace, text)


def render_tree(source, dest):
    if os.path.exists(dest):
        shutil.rmtree(dest)
    for root, dirs, files in os.walk(source):
        dirs.sort()
        rel = os.path.relpath(root, source)
        out_root = dest if rel == "." else os.path.join(dest, substitute(rel, root))
        os.makedirs(out_root, exist_ok=True)
        shutil.copymode(root, out_root)
        for name in sorted(files):
            src_path = os.path.join(root, name)
            dst_path = os.path.join(out_root, substitute(name, src_path))
            if os.path.islink(src_path):
                os.symlink(substitute(os.readlink(src_path), src_path), dst_path)
                continue
            with open(src_path, "rb") as handle:
                data = handle.read()
            try:
                text = data.decode("utf-8")
            except UnicodeDecodeError:
                shutil.copyfile(src_path, dst_path)
            else:
                with open(dst_path, "w", encoding="utf-8", newline="") as handle:
                    handle.write(substitute(text, src_path))
            shutil.copymode(src_path, dst_path)


def main(argv):
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    try:
        render_tree(argv[1], argv[2])
    except KeyError as error:
        sys.stderr.write("render.py: %s\n" % error.args[0])
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
