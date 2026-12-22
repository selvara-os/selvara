/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "cgroup.h"
#include "sockets.h"

#include <QFile>
#include <QFileInfo>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTest>

#include <sys/stat.h>
#include <unistd.h>

// The sock_diag dump on the running kernel: a TCP connection of this
// process is found under its own cgroup, counts as moving data right after
// data moved, and stops counting once it has been quiet for the window.
class SocketsTest : public QObject
{
    Q_OBJECT

    QSet<quint64> ownCgroup()
    {
        // Only the directory itself: a child cgroup is someone else.
        const QString dir = CGroup::directory(CGroup::ofProcess(getpid()));
        struct stat st {
        };
        if (::stat(QFile::encodeName(dir).constData(), &st) != 0) {
            return {};
        }
        return {quint64(st.st_ino)};
    }

private Q_SLOTS:
    void connection()
    {
        const QString dir = CGroup::directory(CGroup::ofProcess(getpid()));
        if (dir.isEmpty() || !QFileInfo::exists(dir + QStringLiteral("/cgroup.procs"))) {
            QSKIP("no cgroup v2 tree visible here");
        }
        const auto before = Sockets::established();
        if (!before) {
            QSKIP("no sock_diag netlink socket here");
        }

        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QTcpSocket client;
        client.connectToHost(QHostAddress::LocalHost, server.serverPort());
        QVERIFY(client.waitForConnected(2000));
        QVERIFY(server.waitForNewConnection(2000));
        QTcpSocket *peer = server.nextPendingConnection();
        QVERIFY(peer);

        const QSet<quint64> ids = ownCgroup();
        QVERIFY(!ids.isEmpty());

        // Connected, nothing sent: no traffic.
        auto now = Sockets::established();
        QVERIFY(now);
        int mine = 0;
        for (const auto &tcp : *now) {
            mine += ids.contains(tcp.cgroupId) ? 1 : 0;
        }
        if (mine == 0) {
            QSKIP("the kernel reports no cgroup for sockets (INET_DIAG_CGROUP_ID)");
        }
        QCOMPARE(mine, 2);
        QVERIFY(!Sockets::recentTraffic(*now, ids, 2000));

        // Data moves: traffic.
        client.write(QByteArray(64 * 1024, 'x'));
        QVERIFY(client.waitForBytesWritten(2000));
        QTRY_VERIFY(peer->bytesAvailable() > 0 || peer->waitForReadyRead(100));
        peer->readAll();
        now = Sockets::established();
        QVERIFY(Sockets::recentTraffic(*now, ids, 2000));
        // Another cgroup's view does not see it.
        QVERIFY(!Sockets::recentTraffic(*now, {quint64(1)}, 2000));

        // Quiet for longer than the window: no traffic.
        QTest::qWait(700);
        now = Sockets::established();
        QVERIFY(!Sockets::recentTraffic(*now, ids, 500));
    }

    void tree()
    {
        const QString dir = CGroup::directory(CGroup::ofProcess(getpid()));
        if (dir.isEmpty() || !QFileInfo::exists(dir + QStringLiteral("/cgroup.procs"))) {
            QSKIP("no cgroup v2 tree visible here");
        }
        QVERIFY(CGroup::processes(dir).contains(getpid()));
        QVERIFY(!CGroup::isFrozen(dir));
        QVERIFY(CGroup::keyedValue(QStringLiteral("/proc/self/io"), "write_bytes:").has_value());
    }
};

QTEST_GUILESS_MAIN(SocketsTest)
#include "socketstest.moc"
