/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>

namespace AskKnowledge
{
// Returns only concise, relevant product facts; an unrelated question gets
// no Selvara-specific context.
QString contextForQuestion(const QString &question);
}
