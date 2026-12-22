// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QString>

// What went wrong in a source, sorted so that the Store can say it in
// plain words; detail is the source's own message.
struct Failure {
    enum Kind {
        None,
        // The source could not be reached.
        Network,
        NoSpace,
        // The password was not given, or the system refused.
        NotAllowed,
        Cancelled,
        // The app is no longer offered.
        NotFound,
        // Another installation or update is running.
        Busy,
        // Other apps need this one.
        Needed,
        Other,
    };
    Kind kind = None;
    QString detail;
};
