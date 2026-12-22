/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>

namespace AskContext
{
struct Paths
{
    QString drmClass = QStringLiteral("/sys/class/drm");
    QString moduleRoot = QStringLiteral("/sys/module");
    QString nvidiaVersion = QStringLiteral("/proc/driver/nvidia/version");
};

// Returns only relevant, low-sensitivity system details, and only when the
// user explicitly opts in for this request.
QString contextForQuestion(const QString &question, bool consentGranted, const Paths &paths = {});
}
