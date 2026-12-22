/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "screenguard.h"

#include <QTest>

class ScreenGuardTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void forgetsDestroyedWindowsFromAllRegistries()
    {
        ScreenGuard guard;
        auto *kept = new QWindow;
        auto *roleOnly = new QWindow;

        guard.keep(kept);
        guard.keepRole(roleOnly);
        guard.m_closed.append({kept, 1});
        guard.m_history.insert(kept, {1, 1});
        guard.m_history.insert(roleOnly, {2, 2});
        QCOMPARE(guard.m_kept.size(), 1);
        QCOMPARE(guard.m_roleOnly.size(), 1);
        QCOMPARE(guard.m_closed.size(), 1);
        QCOMPARE(guard.m_history.size(), 2);

        delete kept;
        QCOMPARE(guard.m_kept.size(), 0);
        QCOMPARE(guard.m_roleOnly.size(), 1);
        QCOMPARE(guard.m_closed.size(), 0);
        QCOMPARE(guard.m_history.size(), 1);
        QCOMPARE(guard.m_registered.size(), 1);

        delete roleOnly;
        QCOMPARE(guard.m_roleOnly.size(), 0);
        QCOMPARE(guard.m_closed.size(), 0);
        QCOMPARE(guard.m_history.size(), 0);
        QCOMPARE(guard.m_registered.size(), 0);
    }

    void repeatedTransientWindowCyclesDoNotAccumulate()
    {
        ScreenGuard guard;
        for (int i = 0; i < 500; ++i) {
            auto *popup = new QWindow;
            guard.keepRole(popup);
            guard.m_closed.append({popup, 1});
            guard.m_history.insert(popup, {i, 1});
            delete popup;
            QCOMPARE(guard.m_roleOnly.size(), 0);
            QCOMPARE(guard.m_closed.size(), 0);
            QCOMPARE(guard.m_history.size(), 0);
            QCOMPARE(guard.m_registered.size(), 0);
        }
    }
};

QTEST_MAIN(ScreenGuardTest)
#include "screenguardtest.moc"
