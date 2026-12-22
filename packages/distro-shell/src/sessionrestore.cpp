/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sessionrestore.h"

#include <KConfig>
#include <KConfigGroup>

#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
// The two values the session manager knows: bring the windows of the last
// logout back, or start with an empty desktop. A value that is neither
// (written by another tool, or by an older KDE) reads as the default.
const QString restorePreviousLogout = u"restorePreviousLogout"_s;
const QString emptySession = u"emptySession"_s;

const QString generalGroup = u"General"_s;
const QString loginModeKey = u"loginMode"_s;
}

QString SessionRestore::configPath()
{
    static const QString path = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/ksmserverrc"_s;
    return path;
}

bool SessionRestore::reopenWindows(const QString &path)
{
    KConfig config(path, KConfig::SimpleConfig);
    const KConfigGroup general(&config, generalGroup);
    return general.readEntry(loginModeKey, restorePreviousLogout) == restorePreviousLogout;
}

void SessionRestore::setReopenWindows(bool reopen, const QString &path)
{
    KConfig config(path, KConfig::SimpleConfig);
    KConfigGroup general(&config, generalGroup);
    const QString wanted = reopen ? restorePreviousLogout : emptySession;
    // Writing the value it already has would still rewrite the file and
    // let the session manager see a change that is none.
    if (general.readEntry(loginModeKey, QString()) == wanted) {
        return;
    }
    general.writeEntry(loginModeKey, wanted);
    config.sync();
}
