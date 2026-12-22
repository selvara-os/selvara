/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sockets.h"

#include <QtGlobal>

#include <algorithm>
#include <cerrno>
#include <cstring>
#include <linux/inet_diag.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/sock_diag.h>
#include <linux/tcp.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

namespace
{
// TCP states of linux/tcp_states.h (not a uapi header): connections that
// can still move data.
constexpr unsigned tcpEstablished = 1;
constexpr unsigned tcpCloseWait = 8;

class Fd
{
public:
    explicit Fd(int fd)
        : m_fd(fd)
    {
    }
    ~Fd()
    {
        if (m_fd >= 0) {
            ::close(m_fd);
        }
    }
    Fd(const Fd &) = delete;
    Fd &operator=(const Fd &) = delete;
    int get() const
    {
        return m_fd;
    }

private:
    int m_fd;
};

bool dumpFamily(int fd, quint8 family, QList<Sockets::Tcp> *out)
{
    struct {
        nlmsghdr header;
        inet_diag_req_v2 request;
    } message{};
    message.header.nlmsg_len = sizeof(message);
    message.header.nlmsg_type = SOCK_DIAG_BY_FAMILY;
    message.header.nlmsg_flags = NLM_F_REQUEST | NLM_F_DUMP;
    message.request.sdiag_family = family;
    message.request.sdiag_protocol = IPPROTO_TCP;
    message.request.idiag_states = (1u << tcpEstablished) | (1u << tcpCloseWait);
    message.request.idiag_ext = 1u << (INET_DIAG_INFO - 1);

    sockaddr_nl kernel{};
    kernel.nl_family = AF_NETLINK;
    if (::sendto(fd, &message, sizeof(message), 0, reinterpret_cast<sockaddr *>(&kernel), sizeof(kernel)) < 0) {
        return false;
    }

    alignas(nlmsghdr) char buffer[32768];
    for (;;) {
        const ssize_t received = ::recv(fd, buffer, sizeof(buffer), 0);
        if (received < 0) {
            if (errno == EINTR) {
                continue;
            }
            return false;
        }
        if (received == 0) {
            return false;
        }
        int remaining = int(received);
        for (auto *h = reinterpret_cast<nlmsghdr *>(buffer); NLMSG_OK(h, remaining); h = NLMSG_NEXT(h, remaining)) {
            if (h->nlmsg_type == NLMSG_DONE) {
                return true;
            }
            if (h->nlmsg_type == NLMSG_ERROR) {
                return false;
            }
            if (h->nlmsg_type != SOCK_DIAG_BY_FAMILY || h->nlmsg_len < NLMSG_LENGTH(sizeof(inet_diag_msg))) {
                continue;
            }
            auto *msg = static_cast<inet_diag_msg *>(NLMSG_DATA(h));
            Sockets::Tcp tcp;
            bool haveInfo = false;
            int attributesLength = int(h->nlmsg_len - NLMSG_LENGTH(sizeof(*msg)));
            for (auto *a = reinterpret_cast<rtattr *>(msg + 1); RTA_OK(a, attributesLength); a = RTA_NEXT(a, attributesLength)) {
                const auto payload = size_t(RTA_PAYLOAD(a));
                if (a->rta_type == INET_DIAG_CGROUP_ID && payload >= sizeof(quint64)) {
                    std::memcpy(&tcp.cgroupId, RTA_DATA(a), sizeof(quint64));
                } else if (a->rta_type == INET_DIAG_INFO) {
                    // An older kernel sends a shorter tcp_info: the rest stays zero.
                    tcp_info info{};
                    std::memcpy(&info, RTA_DATA(a), std::min(payload, sizeof(info)));
                    tcp.lastReceivedMs = info.tcpi_last_data_recv;
                    tcp.lastSentMs = info.tcpi_last_data_sent;
                    tcp.bytesReceived = info.tcpi_bytes_received;
                    tcp.bytesAcked = info.tcpi_bytes_acked;
                    haveInfo = true;
                }
            }
            if (haveInfo && tcp.cgroupId != 0) {
                out->append(tcp);
            }
        }
    }
}
}

std::optional<QList<Sockets::Tcp>> Sockets::established()
{
    const Fd fd(::socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_SOCK_DIAG));
    if (fd.get() < 0) {
        return std::nullopt;
    }
    QList<Tcp> result;
    if (!dumpFamily(fd.get(), AF_INET, &result) || !dumpFamily(fd.get(), AF_INET6, &result)) {
        return std::nullopt;
    }
    return result;
}

bool Sockets::recentTraffic(const QList<Tcp> &connections, const QSet<quint64> &cgroupIds, quint32 windowMs)
{
    for (const Tcp &tcp : connections) {
        if (!cgroupIds.contains(tcp.cgroupId)) {
            continue;
        }
        // A connection that never moved data reports the time since it was
        // opened, so only connections that moved data count. The kernel
        // counts the SYN in tcpi_bytes_acked: one byte is no data
        // (ss -ti of a connection that sent nothing shows bytes_acked:1).
        const bool received = tcp.bytesReceived > 0 && tcp.lastReceivedMs < windowMs;
        const bool sent = tcp.bytesAcked > 1 && tcp.lastSentMs < windowMs;
        if (received || sent) {
            return true;
        }
    }
    return false;
}
