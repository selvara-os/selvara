#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The plan of Settings > Software Update, step by step, against a running
packagekitd (the real PackageKit and its apt backend, on the system bus).

Used by build/scripts/inner/pubcheck-pk.sh inside the build container, on a
system root made from a captured release (status, /etc/apt, package lists).
Each mode follows one updater exactly, call by call and filter by filter:

  old      the updater of Nightly 2.2, 2.2.1 and 2.2.2 (main,
           packages/distro-settings/updates/updatesmodule.cpp, prepare and
           checkRemovals): no refresh; GetUpdates, every id that is not
           "blocked"; UpdatePackages(ONLY_TRUSTED|SIMULATE) of those ids;
           stop on a failure or on a removal of an own package.
  nightly3 the updater of Nightly 3 (prepare, refreshAll, planUpdate,
           listIds, simulate): a refresh of every source; the plan
           of apt-get -s full-upgrade; GetUpdates must offer every planned
           package at the planned version, and no own package may be kept
           back; UpdatePackages(ONLY_TRUSTED|SIMULATE) must give the same
           transaction. A plan that does not work out is made once more
           after a second refresh.

Both also fail when a package of the candidate archive that is installed at
an older version is not in the plan, whatever its name (the forks
xdg-desktop-portal and sddm too, not only ID-*), except a package that only
the system's own held-stack pin holds back and the new base's pin releases:
that one is reported as deferred to the next update (ADR-0834).

Prints one line per finding and ends with "RESULT PASS|FAIL <reason>".
The own packages are those named ID or ID-* (argument 2).

Usage: pk-plan.py old|nightly3 ID
"""
import glob
import os
import re
import subprocess
import sys

from gi.repository import Gio, GLib

INFO = ["unknown", "installed", "available", "low", "enhancement", "normal", "bugfix",
        "important", "security", "blocked", "downloading", "updating", "installing",
        "removing", "cleanup", "obsoleting", "collection-installed",
        "collection-available", "finished", "reinstalling", "downgrading", "preparing",
        "decompressing", "untrusted", "trusted", "unavailable", "critical", "install",
        "remove", "obsolete", "downgrade"]
BLOCKED, UPDATING, INSTALLING, REMOVING, OBSOLETING = 9, 11, 12, 13, 15
REINSTALLING, DOWNGRADING, REMOVE, OBSOLETE = 19, 20, 28, 29
ONLY_TRUSTED = 1 << 1
SIMULATE = 1 << 2
MODE, OWN = sys.argv[1], sys.argv[2]
NATIVE = subprocess.run(["dpkg", "--print-architecture"], capture_output=True, text=True, check=True).stdout.strip()
BUS = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)


def own(key):
    name = key.split(":")[0]
    return name == OWN or name.startswith(OWN + "-")


def key_of(name, arch):
    return name if arch in ("", NATIVE, "all") else f"{name}:{arch}"


def key_of_id(pid):
    fields = pid.split(";")
    return key_of(fields[0], fields[2])


def transaction(method, signature, args):
    """Runs one PackageKit transaction; returns (packages, error, exit)."""
    path = BUS.call_sync("org.freedesktop.PackageKit", "/org/freedesktop/PackageKit",
                         "org.freedesktop.PackageKit", "CreateTransaction", None,
                         GLib.VariantType("(o)"), Gio.DBusCallFlags.NONE, -1, None).unpack()[0]
    loop = GLib.MainLoop()
    out = {"packages": [], "error": None, "exit": None}

    def on_signal(_conn, _sender, _path, _iface, name, params):
        values = params.unpack()
        if name == "Package":
            # The high bits carry the update severity (PackageKit 1.3).
            out["packages"].append((values[0] & 0xFFFF, values[1]))
        elif name == "ErrorCode":
            out["error"] = (values[0], values[1])
        elif name == "Finished":
            out["exit"] = values[0]
            loop.quit()

    sub = BUS.signal_subscribe("org.freedesktop.PackageKit", "org.freedesktop.PackageKit.Transaction",
                               None, path, None, Gio.DBusSignalFlags.NONE, on_signal)
    BUS.call_sync("org.freedesktop.PackageKit", path, "org.freedesktop.PackageKit.Transaction",
                  method, GLib.Variant(signature, args), None, Gio.DBusCallFlags.NONE, -1, None)
    GLib.timeout_add_seconds(1200, loop.quit)
    loop.run()
    BUS.signal_unsubscribe(sub)
    return out["packages"], out["error"], out["exit"]


def error_text(error):
    return "" if not error else f"error {error[0]}: " + error[1].replace("\n", " | ")[:600]


def result(ok, reason):
    print(f"RESULT {'PASS' if ok else 'FAIL'} {reason}", flush=True)
    sys.exit(0 if ok else 1)


def simulate(ids):
    packages, error, status = transaction("UpdatePackages", "(tas)", (ONLY_TRUSTED | SIMULATE, ids))
    installs = {key_of_id(p) for i, p in packages if i in (INSTALLING, UPDATING, DOWNGRADING, REINSTALLING)}
    removals = {key_of_id(p) for i, p in packages if i in (REMOVING, OBSOLETING)}
    return installs, removals, error, status


def old():
    packages, error, status = transaction("GetUpdates", "(t)", (0,))
    if error or status != 1:
        result(False, f"GetUpdates failed, {error_text(error)}")
    ids = [p for i, p in packages if i != BLOCKED]
    # What stays behind: PackageKit 1.3.1 does not list the packages apt
    # keeps back, so they are read from apt's plan of the same lists (the
    # old updater does not look at them: it installs the rest).
    held = sorted({key_of_id(p) for i, p in packages if i == BLOCKED and own(key_of_id(p))} | {k for k in apt_plan()[4] if own(k)})
    print(f"GetUpdates: {len(ids)} ids, blocked own: {' '.join(held) or 'none'}", flush=True)
    if not ids:
        result(True, "nothing offered" + (f", none of {OWN} moves until the lists are new ({' '.join(held)} wait)" if held else ""))
    installs, removals, error, status = simulate(sorted(ids))
    print(f"UpdatePackages(simulate): {len(installs)} installed or upgraded, removed: {' '.join(sorted(removals)) or 'none'}", flush=True)
    if error or status != 1:
        result(False, f"the update stops: {error_text(error)}")
    removed_own = sorted(k for k in removals if own(k))
    if removed_own:
        result(False, f"the update would remove {' '.join(removed_own)} (the updater refuses)")
    # The rule (ADR-0722): all of ours moves, or none of it; never a mix.
    moved_own = sorted(k for k in installs if own(k))
    if held and moved_own:
        result(False, f"a half update: {' '.join(moved_own)} move, {' '.join(held)} stay behind")
    if held:
        result(True, f"{len(installs)} installed or upgraded, none of {OWN} moves until the lists are new ({' '.join(held)} wait)")
    behind = candidate_behind(installs)
    if behind:
        result(False, "the update leaves parts of the set behind: " + "; ".join(behind))
    result(True, f"{len(installs)} installed or upgraded, nothing of {OWN} removed or kept back{deferred_note()}")


DEFERRED = []


def deferred_note():
    return f"; deferred to the next update: {' '.join(DEFERRED)}" if DEFERRED else ""


def new_pins():
    """The held-stack pins of the candidate's base package: {source: version}."""
    pins = {}
    work = os.environ.get("PC_WORK", "")
    debs = sorted(glob.glob(os.path.join(work, "debs-repo", f"{OWN}-base_*.deb"))
                  + glob.glob(os.path.join(work, "candidate-site", "pool", "**", f"{OWN}-base_*.deb"), recursive=True))
    if not debs:
        return pins
    pref = subprocess.run(f"dpkg-deb --fsys-tarfile '{debs[-1]}' | tar -xO --wildcards './etc/apt/preferences.d/*held-stack.pref'",
                          shell=True, capture_output=True, text=True).stdout
    for para in pref.split("\n\n"):
        source = re.search(r"^Package: src:([^:\s]+)", para, re.M)
        version = re.search(r"^Pin: version (\S+)", para, re.M)
        priority = re.search(r"^Pin-Priority: (\d+)", para, re.M)
        if source and version and priority and int(priority.group(1)) >= 990:
            pins[source.group(1)] = version.group(1)
    return pins


def held_by_old_pin(key, have):
    """apt's candidate for KEY is the installed version: the system's pin
    holds it there (an update of the held stack is not offered)."""
    out = subprocess.run(["apt-cache", "policy", key], capture_output=True, text=True,
                         env=dict(os.environ, LC_ALL="C")).stdout
    match = re.search(r"^\s*Candidate: (\S+)", out, re.M)
    return bool(match) and match.group(1) == have


def candidate_behind(planned):
    """Packages of the candidate archive (ours, whatever their name: the
    forks xdg-desktop-portal and sddm too) that are installed at an older
    version and that the plan leaves there. The candidate's lists are the
    file repository (--debs) or the extracted site of pubcheck.sh."""
    behind = []
    deferred = []
    pins = None
    for path in glob.glob("/var/lib/apt/lists/*debs-repo*_Packages*") + glob.glob("/var/lib/apt/lists/*candidate-site*_Packages*"):
        text = subprocess.run(["/usr/lib/apt/apt-helper", "cat-file", path], capture_output=True, text=True).stdout
        for para in text.split("\n\n"):
            name = re.search(r"^Package: (\S+)", para, re.M)
            version = re.search(r"^Version: (\S+)", para, re.M)
            arch = re.search(r"^Architecture: (\S+)", para, re.M)
            if not (name and version):
                continue
            key = key_of(name.group(1), arch.group(1) if arch else "")
            installed = subprocess.run(["dpkg-query", "-W", "-f=${Status} ${Version}", key], capture_output=True, text=True).stdout
            if not installed.startswith("install ok installed "):
                continue
            have = installed.rsplit(" ", 1)[1]
            newer = subprocess.run(["dpkg", "--compare-versions", version.group(1), "gt", have]).returncode == 0
            if newer and key not in planned:
                # Held back only by the system's own pin, which the new base
                # moves to this version: the next update brings it (ADR-0834).
                source = re.search(r"^Source: (\S+)", para, re.M)
                source = source.group(1) if source else name.group(1)
                if pins is None:
                    pins = new_pins()
                if pins.get(source) == version.group(1) and held_by_old_pin(key, have):
                    deferred.append(f"{key} {version.group(1)} deferred to the next update (held at {have} by this system's pin, released by the new one)")
                    continue
                behind.append(f"{key} stays at {have} (the set has {version.group(1)})")
    for line in sorted(set(deferred)):
        print(line, flush=True)
    DEFERRED[:] = sorted({line.split(" ", 1)[0] for line in deferred})
    return sorted(set(behind))


INST = re.compile(r"^Inst (\S+) (?:\[[^\]]*\] )?\((\S+) .*?\[([^\]]+)\]\)")
REMV = re.compile(r"^Remv (\S+)")


def apt_plan():
    run = subprocess.run(["apt-get", "-s", "-q", "full-upgrade"], capture_output=True, text=True,
                         env=dict(os.environ, LC_ALL="C"))
    output = run.stdout + run.stderr
    installs, removals, kept = {}, set(), set()
    in_kept = False
    for line in output.splitlines():
        if line.startswith("The following packages have been kept back"):
            in_kept = True
            continue
        if in_kept and line.startswith("  "):
            kept.update(line.split())
            continue
        in_kept = False
        match = INST.match(line)
        if match:
            token, version, arch = match.group(1), match.group(2), match.group(3)
            name, _, token_arch = token.partition(":")
            installs[key_of(name, token_arch or arch)] = version
            continue
        match = REMV.match(line)
        if match:
            name, _, arch = match.group(1).partition(":")
            removals.add(key_of(name, arch))
    return run.returncode, output, installs, removals, kept


def nightly3_attempt():
    """One refresh and plan; returns (done, retryable, reason)."""
    _, error, status = transaction("RefreshCache", "(b)", (True,))
    if error or status != 1:
        return True, False, f"the refresh fails, the page says so: {error_text(error)}"
    code, output, installs, removals, kept = apt_plan()
    if code != 0:
        return False, True, "apt-get -s full-upgrade fails: " + " | ".join(
            line for line in output.splitlines() if line.startswith(("E:", " ")) or "unmet" in line)[:600]
    removed_own = sorted(k for k in removals if own(k))
    if removed_own:
        return False, True, f"the plan removes {' '.join(removed_own)}"
    kept_own = sorted(k for k in kept if own(k))
    if kept_own:
        return False, True, f"own packages kept back by apt: {' '.join(kept_own)}"
    if not installs and not removals:
        return True, True, "PASS nothing to install"
    packages, error, status = transaction("GetUpdates", "(t)", (0,))
    if error or status != 1:
        return True, False, f"GetUpdates failed, {error_text(error)}"
    known = {key_of_id(p): p for i, p in packages if i not in (BLOCKED, REMOVE, OBSOLETE)}
    missing = sorted(f"{k}={v}" for k, v in installs.items() if known.get(k, ";;").split(";")[1] != v)
    if missing:
        return False, True, f"not offered by GetUpdates: {' '.join(missing)}"
    ids = sorted(known[k] for k in installs)
    sim_installs, sim_removals, error, status = simulate(ids)
    if error or status != 1:
        return False, True, f"PackageKit's simulation fails: {error_text(error)}"
    if any(own(k) for k in sim_removals):
        return False, True, f"PackageKit would remove {' '.join(sorted(k for k in sim_removals if own(k)))}"
    if sim_installs != set(installs) or sim_removals != removals:
        return False, True, ("PackageKit and apt do not agree: only PackageKit "
                             f"{' '.join(sorted(sim_installs - set(installs)))} / only apt {' '.join(sorted(set(installs) - sim_installs))}"
                             f" / removals {' '.join(sorted(sim_removals ^ removals))}")
    behind = candidate_behind(set(installs))
    if behind:
        return True, False, "the update leaves parts of the set behind: " + "; ".join(behind)
    return True, True, f"PASS {len(installs)} installed or upgraded, {len(removals)} removed, nothing of {OWN} removed or kept back{deferred_note()}"


def nightly3():
    # A refresh that fails offers Try Again: a person presses it once. The
    # result names it, and a second failure is a failure (ADR-0976).
    pressed = ""
    for attempt in (1, 2):
        done, _, reason = nightly3_attempt()
        print(f"attempt {attempt}: {reason}", flush=True)
        if reason.startswith("the refresh fails") and not pressed:
            pressed = ", after one Try Again because the first refresh failed"
            done, _, reason = nightly3_attempt()
            print(f"attempt {attempt}, Try Again: {reason}", flush=True)
        if done:
            result(reason.startswith("PASS"), reason.removeprefix("PASS ") + pressed)
    result(False, f"after a second refresh: {reason}")


if MODE == "old":
    old()
elif MODE == "nightly3":
    nightly3()
else:
    sys.exit("usage: pk-plan.py old|nightly3 ID")
