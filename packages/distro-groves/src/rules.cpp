/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "rules.h"

using namespace Qt::Literals::StringLiterals;

Rules::Reason Rules::reason(const Activity &a)
{
    if (a.keepRunning) {
        return Reason::KeepRunning;
    }
    if (a.capturing) {
        return Reason::Call;
    }
    if (a.playingAudio) {
        return Reason::Audio;
    }
    if (a.network) {
        return Reason::Network;
    }
    if (a.disk) {
        return Reason::Disk;
    }
    return Reason::None;
}

QString Rules::name(Reason reason)
{
    switch (reason) {
    case Reason::None:
        return u"none"_s;
    case Reason::KeepRunning:
        return u"keep-running"_s;
    case Reason::Call:
        return u"call"_s;
    case Reason::Audio:
        return u"audio"_s;
    case Reason::Network:
        return u"network"_s;
    case Reason::Disk:
        return u"disk"_s;
    }
    return u"none"_s;
}

bool Rules::isDownloadRate(quint64 bytes, qint64 elapsedMs)
{
    if (elapsedMs <= 0) {
        return false;
    }
    return bytes * 1000 > diskBytesPerSecond * quint64(elapsedMs);
}
