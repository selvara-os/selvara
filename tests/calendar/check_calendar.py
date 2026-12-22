#!/usr/bin/env python3
"""Check Selvara Calendar's local-only package wiring and reminder timer."""

from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parents[2]
PACKAGE = ROOT / "packages/distro-calendar"


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(message)


cmake = (PACKAGE / "CMakeLists.txt").read_text(encoding="utf-8")
store = (PACKAGE / "src/core/calendarstore.cpp").read_text(encoding="utf-8")
archive = (PACKAGE / "src/core/calendararchive.h").read_text(encoding="utf-8")
main = (PACKAGE / "src/main.cpp").read_text(encoding="utf-8")
desktop = (PACKAGE / "data/@DISTRO_ID@-calendar.desktop").read_text(encoding="utf-8")
service = (PACKAGE / "data/@DISTRO_ID@-calendar-reminder.service").read_text(encoding="utf-8")

require("KF6CalendarCore" in cmake, "Calendar must use the verified iCalendar library")
require("class CalendarArchive" in archive, "Calendar storage must stay behind an archive interface")
require("Qt6 Network" not in cmake, "Calendar phase one must not link a network client")
require('"/selvara/calendar"' in store, "Calendar files must use the shared shell directory")
require("QFileSystemWatcher" in (PACKAGE / "src/core/calendarstore.h").read_text(encoding="utf-8"),
        "Calendar storage must refresh from filesystem notifications")
require("Persistent=true" in main and "systemctl" in main, "Reminders must use a persistent user timer")
require("--deliver-reminders" in service, "The one-shot service must deliver reminders")
require("org.freedesktop.Notifications" in main, "Reminders must use desktop notifications")
require("text/calendar;" in desktop and "application/ics;" in desktop,
        "Calendar files must be registered for opening from Files")
require((PACKAGE / "debian/selvara-calendar.1").is_file(), "The installed command must have a manual page")
require("QTimer" not in main.split("static void scheduleNextReminder", 1)[-1].split("static void deliverDueReminders", 1)[0],
        "Reminder scheduling must not poll")

print("Selvara Calendar static checks passed")
