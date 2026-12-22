// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "helpercrash.h"

#include <QtTest>

class HelperCrashTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void webKitTeardownIsLeftOut()
    {
        // As systemd-coredump writes it: mangled symbols.
        const QString trace = QStringLiteral(
            "Process 4242 (WebKitWebProcess) of user 1000 dumped core.\n\n"
            "Stack trace of thread 4242:\n"
            "#0  0x00007f0000000001 __pthread_kill_implementation (libc.so.6 + 0x93e4c)\n"
            "#1  0x00007f0000000002 abort (libc.so.6 + 0x3c2a2)\n"
            "#2  0x00007f0000000003 _ZN3WTF7RunLoop9TimerBaseD2Ev (libjavascriptcoregtk-4.1.so.0 + 0x5e3f10)\n"
            "#3  0x00007f0000000004 _ZN3WTF7RunLoopD2Ev (libjavascriptcoregtk-4.1.so.0 + 0x5e3f20)\n");
        const QString web = QStringLiteral("/usr/lib/x86_64-linux-gnu/webkit2gtk-4.1/WebKitWebProcess");
        QVERIFY(HelperCrash::isTeardown(web, trace));
        // And as a debugger reads it.
        QVERIFY(HelperCrash::isTeardown(web, QStringLiteral("#2 WTF::RunLoop::TimerBase::~TimerBase()")));
    }

    void exitHandlersAreTeardown()
    {
        QVERIFY(HelperCrash::isTeardown(QStringLiteral("/usr/lib/aarch64-linux-gnu/webkit2gtk-4.1/WebKitNetworkProcess"),
                                        QStringLiteral("#1 abort\n#5 __run_exit_handlers (libc.so.6 + 0x40e9c)\n#6 exit")));
        QVERIFY(HelperCrash::isTeardown(QStringLiteral("/usr/lib/qt6/libexec/QtWebEngineProcess"), QStringLiteral("#3 __cxa_finalize")));
    }

    void aHelperThatCrashesElsewhereIsReported()
    {
        // The web process crashing while it renders a page is a real crash.
        QVERIFY(!HelperCrash::isTeardown(QStringLiteral("/usr/lib/x86_64-linux-gnu/webkit2gtk-4.1/WebKitWebProcess"),
                                         QStringLiteral("#0 raise\n#1 abort\n#2 WebCore::RenderBox::layout()\n#3 WebCore::FrameView::layout()")));
    }

    void anUnreadableTraceIsReported()
    {
        QVERIFY(!HelperCrash::isTeardown(QStringLiteral("/usr/lib/x86_64-linux-gnu/webkit2gtk-4.1/WebKitWebProcess"), QString()));
        QVERIFY(!HelperCrash::isTeardown(QStringLiteral("/usr/lib/x86_64-linux-gnu/webkit2gtk-4.1/WebKitWebProcess"),
                                         QStringLiteral("Process 1 (WebKitWebProcess) of user 1000 dumped core.")));
    }

    void otherProgramsAreReported()
    {
        // The same frames in an application: the application's own crash.
        QVERIFY(!HelperCrash::isTeardown(QStringLiteral("/usr/bin/kate"), QStringLiteral("#2 __run_exit_handlers\n#3 exit")));
        QVERIFY(!HelperCrash::isTeardown(QStringLiteral("/usr/bin/selvara-shell"), QStringLiteral("WTF::RunLoop::TimerBase::~TimerBase()")));
        QVERIFY(!HelperCrash::isTeardown(QString(), QStringLiteral("__run_exit_handlers")));
    }
};

QTEST_APPLESS_MAIN(HelperCrashTest)
#include "helpercrashtest.moc"
