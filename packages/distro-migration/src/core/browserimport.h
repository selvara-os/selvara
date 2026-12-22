// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "inspector.h"

namespace Migration
{

// The profile of this system that receives the data: LibreWolf, which comes
// with the system, or Firefox when that is what is installed.
struct BrowserTarget {
    QString app;
    // The profile folder; empty when the browser is not installed.
    QString profile;
    // True when the profile has to be created.
    bool create = false;
    QString base;
    // Where the browser is installed, as the browser itself sees the path;
    // it names the profile the browser takes for its own (installs.ini).
    QString installDir;
};

// The name of an install in profiles.ini and installs.ini: Firefox's hash
// (CityHash64 1.0.3 of the path in UTF-16, as 16 upper-case hex digits) of
// a path of at most 32 characters.
QString installHash(const QString &installDir);

BrowserTarget findBrowserTarget(const QString &home);

struct BrowserChoice {
    bool passwords = false;
    bool extensions = false;
};

struct BookmarksOutcome {
    // How many bookmarks each source brought, in the order given.
    QList<int> counts;
    // Whether the browser takes them by itself at its next start;
    // otherwise they are in FILE, for "Import from file".
    bool automatic = false;
    QString file;
    // "running" when the browser is open and nothing was written.
    QString blocked;
};

struct BrowserOutcome {
    // Passwords: how many were moved; SKIPPED says why none ("exists",
    // "locked" or empty).
    int passwords = 0;
    QString passwordsSkipped;
    int extensions = 0;
    // "running" when the browser is open and nothing was written.
    QString blocked;
};

// The bookmarks of every source in one file. With more than one source each
// goes in a folder of its own, named by TITLES. FALLBACK_DIR receives the
// file when the browser cannot take it by itself.
BookmarksOutcome importBookmarks(const QList<BrowserItem> &sources, const QStringList &titles, const BrowserTarget &target, const QString &fallbackDir);

// Passwords and extensions of one profile.
BrowserOutcome importBrowser(const BrowserItem &source, const BrowserChoice &choice, const BrowserTarget &target, const QString &fallbackDir);

}
