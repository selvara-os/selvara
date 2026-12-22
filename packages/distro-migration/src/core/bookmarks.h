// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QList>
#include <QString>

namespace Migration
{

struct Bookmark {
    bool folder = false;
    QString title;
    QString url;
    // Seconds since 1970; 0 when unknown.
    qint64 added = 0;
    // "toolbar" or "unfiled" for the two folders a browser keeps apart.
    QString special;
    QList<Bookmark> children;
};

// The bookmarks of a Firefox-family profile (places.sqlite) and of a
// Chromium-family profile (the Bookmarks file), read from a copy so that
// the profile is never touched. The top level holds the menu's own entries
// and the "toolbar" and "unfiled" folders.
Bookmark firefoxBookmarks(const QString &profile);
Bookmark chromiumBookmarks(const QString &profile);

int bookmarkCount(const Bookmark &root);

// The Netscape bookmark file that every browser can import.
QByteArray netscapeHtml(const Bookmark &root);

// The number of rows of QUERY in the database FILE, read from a copy;
// -1 when it cannot be opened.
int countRows(const QString &file, const QString &query);

}
