// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QDateTime>
#include <QList>
#include <QString>
#include <QUrl>

// Earlier versions of a file, kept like macOS does when it saves for you
// (ADR-0261): before every save the previous content is stored under
// ~/.local/share/@DISTRO_ID@/text-editor/versions/<file id>/, the newest
// fifty are kept. Untitled documents are drafts in .../drafts/.
class VersionStore
{
public:
    struct Version {
        QString path;
        QDateTime time;
    };

    static QString draftsDir();
    static void keep(const QUrl &file, const QByteArray &previous);
    static QList<Version> versions(const QUrl &file);

private:
    static QString versionsDir(const QUrl &file);
};
