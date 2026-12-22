#!/usr/bin/env python3
"""Sample what every KWin main thread is doing, inside the test VM.

Runs as root (the gate starts it as a transient system unit, so it lives
through logouts). Every 100 ms it writes one line per kwin_wayland process
(the session compositor and the login screen's) to samples.tsv: the main
thread's state, page faults, CPU time, run-queue wait and kernel wait channel,
the CPU time of all its other threads (Mesa's llvmpipe workers among them),
with the system's memory, I/O and CPU pressure totals. A second process, with
the user's identity, asks the session's KWin for a property over D-Bus every
100 ms; the call is answered on KWin's main thread, so its latency is how
long that thread was busy (pings.tsv: calls slower than 100 ms, plus a line
every 10 s to show the probe ran).

KWin's "The main thread was hanging temporarily!" line means a pageflip
event stayed unprocessed for one second (src/backends/drm/
drm_commit_thread.cpp, DrmGpu::s_pageflipTimeout); the samples just before
it say whether the thread was running, waiting for the CPU, or blocked in
the kernel (page faults under memory pressure, I/O).

Usage: kwin-stall-probe.py OUT_DIR USER_UID
"""

import os
import sys
import time

INTERVAL = 0.1


def read(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return ""


def pressure(kind, line):
    for row in read(f"/proc/pressure/{kind}").splitlines():
        if row.startswith(line):
            return row.rsplit("total=", 1)[-1]
    return "-"


def mem_available_kb():
    for row in read("/proc/meminfo").splitlines():
        if row.startswith("MemAvailable:"):
            return row.split()[1]
    return "-"


def kwin_pids():
    pids = []
    for entry in os.listdir("/proc"):
        if entry.isdigit() and read(f"/proc/{entry}/comm").strip() == "kwin_wayland":
            pids.append(int(entry))
    return pids


def sample_loop(out_dir):
    with open(os.path.join(out_dir, "samples.tsv"), "a", buffering=1) as out:
        out.write("wall\tpid\tuid\tstate\tminflt\tmajflt\tcpu_ticks\trun_ns\twait_ns\twchan"
                  "\tmem_full_us\tio_full_us\tcpu_some_us\tmem_avail_kb\tthreads_run_ns\n")
        while True:
            wall = f"{time.time():.3f}"
            mem = pressure("memory", "full")
            io = pressure("io", "full")
            cpu = pressure("cpu", "some")
            avail = mem_available_kb()
            for pid in kwin_pids():
                stat = read(f"/proc/{pid}/stat")
                if not stat:
                    continue
                fields = stat.rsplit(")", 1)[-1].split()
                # fields[0] is field 3 of proc_pid_stat(5).
                state, minflt, majflt = fields[0], fields[7], fields[9]
                ticks = int(fields[11]) + int(fields[12])
                sched = read(f"/proc/{pid}/schedstat").split() or ["-", "-"]
                wchan = read(f"/proc/{pid}/wchan").strip() or "-"
                if state == "D":
                    # The system call it is blocked in, and the file when its
                    # first argument is a descriptor (an fsync, a write).
                    call = read(f"/proc/{pid}/syscall").split()
                    if len(call) > 1:
                        target = ""
                        try:
                            target = os.readlink(f"/proc/{pid}/fd/{int(call[1], 16)}")
                        except (OSError, ValueError):
                            pass
                        wchan += f"|syscall {call[0]} {target}".rstrip()
                uid = read(f"/proc/{pid}/loginuid").strip() or "-"
                others = 0
                try:
                    for tid in os.listdir(f"/proc/{pid}/task"):
                        if tid != str(pid):
                            others += int((read(f"/proc/{pid}/task/{tid}/schedstat").split() or ["0"])[0])
                except OSError:
                    pass
                out.write(f"{wall}\t{pid}\t{uid}\t{state}\t{minflt}\t{majflt}\t{ticks}\t{sched[0]}\t"
                          f"{sched[1]}\t{wchan}\t{mem}\t{io}\t{cpu}\t{avail}\t{others}\n")
            time.sleep(INTERVAL)


def ping_loop(out_dir, uid):
    # Opened before the identity changes: the directory is root's.
    out = open(os.path.join(out_dir, "pings.tsv"), "a", buffering=1)
    os.setgroups([])
    os.setgid(uid)
    os.setuid(uid)
    os.environ["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path=/run/user/{uid}/bus"
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib

    with out:
        out.write("wall\tlatency_ms\tnote\n")
        bus = None
        last_beat = 0.0
        while True:
            start = time.time()
            note = "ok"
            try:
                if bus is None or bus.is_closed():
                    bus = Gio.DBusConnection.new_for_address_sync(
                        os.environ["DBUS_SESSION_BUS_ADDRESS"],
                        Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
                        | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
                bus.call_sync("org.kde.KWin", "/KWin", "org.freedesktop.DBus.Properties", "Get",
                              GLib.Variant("(ss)", ("org.kde.KWin", "showingDesktop")),
                              None, Gio.DBusCallFlags.NO_AUTO_START, 10000, None)
            except GLib.Error as error:
                note = "error " + error.message.replace("\t", " ")[:120]
                bus = None
            latency = (time.time() - start) * 1000
            if latency > 100 or note != "ok" and start - last_beat > 5 or start - last_beat > 10:
                out.write(f"{start:.3f}\t{latency:.0f}\t{note}\n")
                last_beat = start
            if note != "ok":
                time.sleep(1)
            time.sleep(INTERVAL)


def main():
    out_dir, uid = sys.argv[1], int(sys.argv[2])
    os.makedirs(out_dir, exist_ok=True)
    if os.fork() == 0:
        ping_loop(out_dir, uid)
        os._exit(0)
    sample_loop(out_dir)


if __name__ == "__main__":
    main()
