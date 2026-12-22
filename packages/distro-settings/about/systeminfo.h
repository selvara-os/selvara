// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QString>

// Hardware and system facts shown on the About page. Every function reads
// local files or APIs only; nothing touches the network.
namespace SystemInfo
{
QString processor();
QString memory();
QString graphics();
QString environment();
QString kernel();
}
