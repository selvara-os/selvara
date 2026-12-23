/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "clipboardowner.h"

// The test has no Wayland session to offer a selection in.
bool ClipboardOwner::offer(const QList<Format> &)
{
    return false;
}
