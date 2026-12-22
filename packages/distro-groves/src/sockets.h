/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QSet>

#include <optional>

// The TCP connections of the system, from the kernel's sock_diag netlink
// interface (sock_diag(7)): one dump, no process is looked at. Each
// connection carries the cgroup of the process that made it
// (INET_DIAG_CGROUP_ID) and the kernel's tcp_info, whose
// tcpi_last_data_recv and tcpi_last_data_sent say how many milliseconds ago
// data last moved.
namespace Sockets
{
struct Tcp {
    quint64 cgroupId = 0;
    quint32 lastReceivedMs = 0;
    quint32 lastSentMs = 0;
    quint64 bytesReceived = 0;
    quint64 bytesAcked = 0;
};

// Every established TCP connection, IPv4 and IPv6; nothing when the
// netlink socket cannot be opened.
std::optional<QList<Tcp>> established();

// True when a connection of one of the cgroups moved data within the window.
bool recentTraffic(const QList<Tcp> &connections, const QSet<quint64> &cgroupIds, quint32 windowMs);
}
