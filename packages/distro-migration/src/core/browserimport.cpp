// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "browserimport.h"

#include "bookmarks.h"
#include "fsutil.h"

#include <QByteArray>
#include <QDir>
#include <QFile>
#include <QFileInfo>

namespace Migration
{

namespace
{

// CityHash64 version 1.0.3 for inputs of up to 64 bytes: all that Firefox's
// install hash of a short path needs.
namespace city
{
constexpr quint64 k0 = 0xc3a5c85c97cb3127ULL;
constexpr quint64 k1 = 0xb492b66fbe98f273ULL;
constexpr quint64 k2 = 0x9ae16a3b2f90404fULL;
constexpr quint64 k3 = 0xc949d7c7509e6557ULL;

quint64 fetch64(const char *p)
{
    quint64 v = 0;
    for (int i = 7; i >= 0; --i) {
        v = (v << 8) | static_cast<quint8>(p[i]);
    }
    return v;
}
quint32 fetch32(const char *p)
{
    quint32 v = 0;
    for (int i = 3; i >= 0; --i) {
        v = (v << 8) | static_cast<quint8>(p[i]);
    }
    return v;
}
quint64 rotate(quint64 v, int shift)
{
    return shift == 0 ? v : (v >> shift) | (v << (64 - shift));
}
quint64 shiftMix(quint64 v)
{
    return v ^ (v >> 47);
}
quint64 hash16(quint64 lo, quint64 hi)
{
    constexpr quint64 mul = 0x9ddfea08eb382d69ULL;
    quint64 a = (lo ^ hi) * mul;
    a ^= a >> 47;
    quint64 b = (hi ^ a) * mul;
    b ^= b >> 47;
    return b * mul;
}
quint64 hash(const QByteArray &data)
{
    const char *s = data.constData();
    const quint64 len = quint64(data.size());
    if (len <= 16) {
        if (len > 8) {
            const quint64 a = fetch64(s);
            const quint64 b = fetch64(s + len - 8);
            return hash16(a, rotate(b + len, int(len))) ^ b;
        }
        if (len >= 4) {
            return hash16(len + (quint64(fetch32(s)) << 3), fetch32(s + len - 4));
        }
        if (len > 0) {
            const quint32 a = quint8(s[0]);
            const quint32 b = quint8(s[len >> 1]);
            const quint32 c = quint8(s[len - 1]);
            const quint32 y = a + (b << 8);
            const quint32 z = quint32(len) + (c << 2);
            return shiftMix(y * k2 ^ z * k3) * k2;
        }
        return k2;
    }
    if (len <= 32) {
        const quint64 a = fetch64(s) * k1;
        const quint64 b = fetch64(s + 8);
        const quint64 c = fetch64(s + len - 8) * k2;
        const quint64 d = fetch64(s + len - 16) * k0;
        return hash16(rotate(a - b, 43) + rotate(c, 30) + d, a + rotate(b ^ k3, 20) - c + len);
    }
    quint64 z = fetch64(s + 24);
    quint64 a = fetch64(s) + (len + fetch64(s + len - 16)) * k0;
    quint64 b = rotate(a + z, 52);
    quint64 c = rotate(a, 37);
    a += fetch64(s + 8);
    c += rotate(a, 7);
    a += fetch64(s + 16);
    const quint64 vf = a + z;
    const quint64 vs = b + rotate(a, 31) + c;
    a = fetch64(s + 16) + fetch64(s + len - 32);
    z = fetch64(s + len - 8);
    b = rotate(a + z, 52);
    c = rotate(a, 37);
    a += fetch64(s + len - 24);
    c += rotate(a, 7);
    a += fetch64(s + len - 16);
    const quint64 wf = a + z;
    const quint64 ws = b + rotate(a, 31) + c;
    const quint64 r = shiftMix((vf + ws) * k2 + (wf + vs) * k0);
    return shiftMix(r * k0 + vs) * k2;
}
}

struct Candidate {
    const char *base;
    const char *app;
    const char *flatpak;
    // Where that Flatpak keeps the browser.
    const char *installDir;
};

bool flatpakInstalled(const QString &id, const QString &home)
{
    return QFileInfo(QStringLiteral("/var/lib/flatpak/app/") + id).isDir() || QFileInfo(home + u"/.local/share/flatpak/app/" + id).isDir();
}

QString defaultProfile(const QString &base)
{
    QFile file(base + u"/profiles.ini");
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    QString first;
    QString section;
    QString path;
    bool relative = true;
    bool isDefault = false;
    QString found;
    auto flush = [&] {
        if (section.startsWith(u"Profile") && !path.isEmpty()) {
            const QString full = relative ? base + u'/' + path : path;
            if (first.isEmpty()) {
                first = full;
            }
            if (isDefault && found.isEmpty()) {
                found = full;
            }
        }
        path.clear();
        relative = true;
        isDefault = false;
    };
    for (const QString &raw : QString::fromUtf8(file.readAll()).split(u'\n')) {
        const QString line = raw.trimmed();
        if (line.startsWith(u'[') && line.endsWith(u']')) {
            flush();
            section = line.mid(1, line.size() - 2);
        } else if (line.startsWith(u"Path=")) {
            path = line.mid(5);
        } else if (line == u"IsRelative=0") {
            relative = false;
        } else if (line == u"Default=1") {
            isDefault = true;
        }
    }
    flush();
    return found.isEmpty() ? first : found;
}

void addUserPref(const QString &profile, const QString &line)
{
    QFile file(profile + u"/user.js");
    QByteArray content;
    if (file.open(QIODevice::ReadOnly)) {
        content = file.readAll();
        file.close();
    }
    if (content.contains(line.toUtf8())) {
        return;
    }
    if (!content.isEmpty() && !content.endsWith('\n')) {
        content += '\n';
    }
    content += line.toUtf8() + '\n';
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        file.write(content);
    }
}

// A profile of a browser that was installed but never opened is made where
// the browser looks for it.
void prepareProfile(const BrowserTarget &target)
{
    if (!target.create) {
        return;
    }
    QDir().mkpath(target.profile);
    // The install section makes the browser take this profile for its own;
    // without it a browser that was never opened makes a profile of its
    // own and leaves this one unused.
    const QString hash = installHash(target.installDir);
    const QString name = QFileInfo(target.profile).fileName();
    QFile ini(target.base + u"/profiles.ini");
    if (!ini.exists() && ini.open(QIODevice::WriteOnly)) {
        ini.write(QStringLiteral("[Profile0]\nName=default-release\nIsRelative=1\nPath=%1\nDefault=1\n\n[Install%2]\nDefault=%1\nLocked=1\n\n[General]\nStartWithLastProfile=1\nVersion=2\n")
                      .arg(name, hash)
                      .toUtf8());
    }
    QFile installs(target.base + u"/installs.ini");
    if (!installs.exists() && installs.open(QIODevice::WriteOnly)) {
        installs.write(QStringLiteral("[%2]\nDefault=%1\nLocked=1\n").arg(name, hash).toUtf8());
    }
}

}

QString installHash(const QString &installDir)
{
    const QByteArray utf16(reinterpret_cast<const char *>(installDir.utf16()), installDir.size() * 2);
    return QStringLiteral("%1").arg(city::hash(utf16), 16, 16, QLatin1Char('0')).toUpper();
}

BrowserTarget findBrowserTarget(const QString &home)
{
    static const Candidate candidates[] = {{".var/app/io.gitlab.librewolf-community/.librewolf", "LibreWolf", "io.gitlab.librewolf-community", "/app/lib/librewolf"},
                                           {".librewolf", "LibreWolf", nullptr, nullptr},
                                           {".var/app/org.mozilla.firefox/.mozilla/firefox", "Firefox", "org.mozilla.firefox", "/app/lib/firefox"},
                                           {".mozilla/firefox", "Firefox", nullptr, nullptr}};
    for (const Candidate &candidate : candidates) {
        BrowserTarget target;
        target.app = QLatin1String(candidate.app);
        target.base = home + u'/' + QLatin1String(candidate.base);
        const QString profile = defaultProfile(target.base);
        if (!profile.isEmpty() && QFileInfo(profile).isDir()) {
            target.profile = profile;
            return target;
        }
        // Installed but never opened: the profile is made here, where the
        // browser looks for it.
        if (candidate.flatpak && flatpakInstalled(QLatin1String(candidate.flatpak), home)) {
            target.profile = target.base + u"/import.default-release";
            target.installDir = QLatin1String(candidate.installDir);
            target.create = true;
            return target;
        }
    }
    return {};
}

BookmarksOutcome importBookmarks(const QList<BrowserItem> &sources, const QStringList &titles, const BrowserTarget &target, const QString &fallbackDir)
{
    BookmarksOutcome outcome;
    QList<Bookmark> trees;
    int used = 0;
    for (const BrowserItem &source : sources) {
        Bookmark tree = source.family == BrowserFamily::Firefox ? firefoxBookmarks(source.path) : chromiumBookmarks(source.path);
        const int count = bookmarkCount(tree);
        outcome.counts.append(count);
        trees.append(tree);
        used += count > 0 ? 1 : 0;
    }
    const bool targetOk = !target.profile.isEmpty();
    if (targetOk && QFileInfo(target.profile + u"/lock").isSymLink()) {
        outcome.blocked = QStringLiteral("running");
        outcome.counts = QList<int>(sources.size(), 0);
        return outcome;
    }
    if (used == 0) {
        return outcome;
    }
    Bookmark merged;
    merged.folder = true;
    for (int i = 0; i < trees.size(); ++i) {
        if (outcome.counts.at(i) == 0) {
            continue;
        }
        if (used == 1) {
            merged = trees.at(i);
        } else {
            Bookmark folder;
            folder.folder = true;
            folder.title = titles.value(i);
            folder.children = trees.at(i).children;
            merged.children.append(folder);
        }
    }
    const QByteArray html = netscapeHtml(merged);
    // Firefox that has never been opened takes bookmarks.html at its first
    // start. LibreWolf ignores it (its policy NoDefaultBookmarks, checked in
    // a VM), and a browser that has been used would have its bookmarks
    // replaced by the import: for those the file is left for the person to
    // import from the bookmarks window.
    const bool automatic = targetOk && target.app == u"Firefox" && !QFileInfo::exists(target.profile + u"/places.sqlite")
        && !QFileInfo::exists(target.profile + u"/bookmarks.html");
    QString destination;
    if (automatic) {
        prepareProfile(target);
        QDir().mkpath(target.profile);
        destination = target.profile + u"/bookmarks.html";
    } else {
        QDir().mkpath(fallbackDir);
        destination = uniqueChild(fallbackDir, QStringLiteral("Bookmarks.html"));
    }
    QFile out(destination);
    if (out.open(QIODevice::WriteOnly | QIODevice::NewOnly) && out.write(html) == html.size()) {
        out.close();
        if (automatic) {
            addUserPref(target.profile, QStringLiteral("user_pref(\"browser.places.importBookmarksHTML\", true);"));
            outcome.automatic = true;
        }
        outcome.file = destination;
    } else {
        outcome.counts = QList<int>(sources.size(), 0);
    }
    return outcome;
}

BrowserOutcome importBrowser(const BrowserItem &source, const BrowserChoice &choice, const BrowserTarget &target, const QString &)
{
    BrowserOutcome outcome;
    const bool firefox = source.family == BrowserFamily::Firefox;
    const bool target_ok = !target.profile.isEmpty();
    if (target_ok && QFileInfo(target.profile + u"/lock").isSymLink()) {
        outcome.blocked = QStringLiteral("running");
        return outcome;
    }
    if (target_ok) {
        prepareProfile(target);
    }

    if (choice.passwords) {
        if (!firefox || !source.passwordsMovable) {
            outcome.passwordsSkipped = QStringLiteral("locked");
        } else if (!target_ok) {
            outcome.passwordsSkipped = QStringLiteral("no-browser");
        } else if (QFileInfo::exists(target.profile + u"/logins.json") || QFileInfo::exists(target.profile + u"/key4.db")) {
            outcome.passwordsSkipped = QStringLiteral("exists");
        } else {
            QDir().mkpath(target.profile);
            CopyResult unused;
            const bool ok = copyFile(source.path + u"/key4.db", target.profile + u"/key4.db", &unused)
                && copyFile(source.path + u"/logins.json", target.profile + u"/logins.json", &unused);
            if (ok) {
                // Only the owner reads them, whatever the source's mode was.
                QFile::setPermissions(target.profile + u"/key4.db", QFileDevice::ReadOwner | QFileDevice::WriteOwner);
                QFile::setPermissions(target.profile + u"/logins.json", QFileDevice::ReadOwner | QFileDevice::WriteOwner);
                outcome.passwords = source.passwords;
            } else {
                QFile::remove(target.profile + u"/key4.db");
                QFile::remove(target.profile + u"/logins.json");
                outcome.passwordsSkipped = QStringLiteral("failed");
            }
        }
    }

    if (choice.extensions && firefox && target_ok) {
        const QString from = source.path + u"/extensions";
        const QFileInfoList files = QDir(from).entryInfoList(QStringList{QStringLiteral("*.xpi")}, QDir::Files);
        QDir().mkpath(target.profile + u"/extensions");
        for (const QFileInfo &file : files) {
            CopyResult unused;
            const QString destination = target.profile + u"/extensions/" + file.fileName();
            if (!QFileInfo::exists(destination) && copyFile(file.filePath(), destination, &unused)) {
                ++outcome.extensions;
            }
        }
    }
    return outcome;
}

}
