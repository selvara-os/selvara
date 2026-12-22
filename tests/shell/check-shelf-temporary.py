#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The taskbar shelf and the Temporary folder (ADR-0929, ADR-0936).

Usage: check-shelf-temporary.py

- Static: the shelf copies through `add`, deletes through `remove`, only by
  the copy's id, and says plainly when a copy fails; the shell recommends
  the package; the words about it are translated.
- Real: the program's own `add` and `remove`, in a private home, give the
  JSON the shelf reads (added[id, path]; the copy is deleted for good, with
  no Trash; the original stays). Skipped where extended attributes are not
  available.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[2]
shell = root / "packages/distro-shell"
failures = []


def expect(ok, text):
    if not ok:
        failures.append(text)


cpp = (shell / "src/fileshelf.cpp").read_text(encoding="utf-8")
header = (shell / "src/fileshelf.h").read_text(encoding="utf-8")
control = (shell / "debian/control").read_text(encoding="utf-8")
po_it = (shell / "po/it/@DISTRO_ID@-shell.po").read_text(encoding="utf-8")
popover = (shell / "src/qml/TaskbarActivityPopover.qml").read_text(encoding="utf-8")

expect('u"add"_s' in cpp and 'u"remove"_s' in cpp, "the shelf does not call add and remove")
expect("copyId" in cpp and "removeCopies({id})" in cpp, "a row is not removed by the id of its copy")
expect("unlink" not in cpp and "QFile::remove" not in cpp and "QDir" not in cpp, "the shelf deletes files itself")
expect("copyFailed" in header and "wasn't kept" in cpp, "a failed copy is not said")
expect("@DISTRO_ID@-temporary" in control, "the shell does not recommend the Temporary package")
expect("Removing one deletes only the copy." in popover, "the popover does not say what removing does")
for text in ("These are copies in Temporary. Drag one out to use it. Removing one deletes only the copy.", "%1 wasn't kept"):
    expect(f'msgid "{text}"' in po_it, f"no Italian translation: {text!r}")

source = root / "packages/distro-temporary/src/temporary.py"
base = Path(tempfile.mkdtemp(prefix="shelf-temporary-", dir=root / "out"))
try:
    program = base / "temporary"
    text = source.read_text(encoding="utf-8")
    for token, value in (("@DISTRO_ID@", "selvara"), ("@DISTRO_NAME@", "SelvaraOS"), ("@DISTRO_MAINTAINER@", "Test")):
        text = text.replace(token, value)
    program.write_text(text, encoding="utf-8")
    home = base / "home"
    for sub in (".config", ".local/share", ".local/state", ".cache", "Documents", "Downloads"):
        (home / sub).mkdir(parents=True)
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "LANG": "C.UTF-8", "XDG_CONFIG_HOME": str(home / ".config"),
           "XDG_DATA_HOME": str(home / ".local/share"), "XDG_STATE_HOME": str(home / ".local/state"), "XDG_CACHE_HOME": str(home / ".cache")}
    original = home / "Documents" / "report final.txt"
    original.write_text("an invented line\n", encoding="utf-8")

    def run(*arguments):
        done = subprocess.run([sys.executable, "-I", str(program), *arguments], env=env, capture_output=True, text=True, cwd=base)
        return done.returncode, json.loads(done.stdout or "{}"), done.stderr

    code, added, error = run("add", str(original))
    if "error" in added and "attribute" in added["error"].lower():
        print("check-shelf-temporary: real part skipped (no extended attributes here)")
    else:
        expect(code == 0 and len(added.get("added", [])) == 1, f"add: {code} {added} {error}")
        if added.get("added"):
            copy = added["added"][0]
            expect(copy["path"] != str(original) and Path(copy["path"]).read_text(encoding="utf-8") == "an invented line\n", "the copy is not a copy")
            expect(re.fullmatch(r"[0-9a-f]{32}", copy["id"]) is not None, f"the id is not what the shelf expects: {copy['id']!r}")
            code, removed, error = run("remove", copy["id"])
            expect(removed.get("results", [{}])[0].get("result") == "removed", f"remove: {removed} {error}")
            expect(not Path(copy["path"]).exists(), "the copy is still there after remove")
            expect(original.exists(), "the original is gone")
            trash = home / ".local/share/Trash/files"
            expect(not trash.exists() or not any(trash.iterdir()), "the copy went to the Trash")
finally:
    shutil.rmtree(base, ignore_errors=True)

if failures:
    print("check-shelf-temporary: FAILED")
    for failure in failures:
        print(" -", failure)
    sys.exit(1)
print("check-shelf-temporary: ok")
