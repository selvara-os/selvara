// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QString>

// Crashes of helper processes that do not concern the person at the
// computer (Nightly 3, Block 1 item 4). A browser engine starts helper
// processes for an application (WebKitGTK: WebKitWebProcess,
// WebKitNetworkProcess, WebKitGPUProcess; Qt WebEngine: QtWebEngineProcess).
// One of them can abort while it is being torn down (WebKitGTK 2.54 in
// WTF::RunLoop::TimerBase's destructor, when a Tauri launcher starts a game)
// after everything it had to do was done: the application goes on. Offering
// a crash report for it is noise, so the monitor writes it to the journal
// and says nothing.
//
// Only what is positively recognised is left out: the program is one of the
// helpers above AND its stack trace shows the teardown (a destructor of the
// run loop or its timers, or the process's exit handlers). A helper that
// crashes anywhere else, or whose stack trace could not be read, is
// reported like any other crash.
//
// TODO(verify): the full stack trace of the tester's crash (Millida Launcher
// 2.9.0, libwebkit2gtk-4.1 2.54.0) is not available here. The frames above
// come from the description in the directive (SIGABRT in the destructor of
// WTF::RunLoop::TimerBase) and the usual exit-time frames. Check them
// against the real trace from the tester (coredumpctl info WebKitWebProcess)
// and add the frames that are missing.
namespace HelperCrash
{
// `executable` is COREDUMP_EXE, `message` the journal entry's MESSAGE (the
// stack trace systemd-coredump wrote, when it could).
bool isTeardown(const QString &executable, const QString &message);
}
