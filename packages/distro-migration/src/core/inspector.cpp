// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "inspector.h"

#include "bookmarks.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSet>
#include <QTextStream>

namespace Migration
{

namespace
{

QString readText(const QString &path, qint64 limit = 64 * 1024 * 1024)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(file.read(limit));
}

QString unquote(QString value)
{
    value = value.trimmed();
    if (value.size() >= 2 && ((value.startsWith(u'"') && value.endsWith(u'"')) || (value.startsWith(u'\'') && value.endsWith(u'\'')))) {
        value = value.mid(1, value.size() - 2);
    }
    return value;
}

// The value of KEY in a file of KEY=value lines (os-release, user-dirs).
QString keyValue(const QString &text, const QString &key)
{
    const QStringList lines = text.split(u'\n');
    for (const QString &line : lines) {
        const QString trimmed = line.trimmed();
        if (trimmed.startsWith(key + u'=')) {
            return unquote(trimmed.mid(key.size() + 1));
        }
    }
    return {};
}

bool isHomeLike(const QString &dir)
{
    static const QStringList markers = {QStringLiteral(".config"), QStringLiteral(".local"), QStringLiteral(".bashrc"), QStringLiteral(".profile"),
                                        QStringLiteral("Documents"), QStringLiteral(".mozilla"), QStringLiteral(".zshrc")};
    for (const QString &marker : markers) {
        if (QFileInfo::exists(dir + u'/' + marker)) {
            return true;
        }
    }
    return false;
}

QList<SourceUser> usersIn(const QString &homes)
{
    QList<SourceUser> users;
    const QFileInfoList entries = QDir(homes).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QFileInfo &entry : entries) {
        if (entry.fileName() == u"lost+found" || entry.isSymLink()) {
            continue;
        }
        if (entry.ownerId() >= 1000 || isHomeLike(entry.filePath())) {
            SourceUser user;
            user.name = entry.fileName();
            user.home = entry.filePath();
            user.readable = QDir(entry.filePath()).isReadable() && entry.isExecutable();
            users.append(user);
        }
    }
    return users;
}

// The directory that /home of the system at ROOT is, from its fstab, when
// it lives on a disk of its own or in its own Btrfs subvolume.
QString homeFromFstab(const QString &root, const QList<OpenDisk> &disks, bool *declared)
{
    *declared = false;
    const QStringList lines = readText(root + u"/etc/fstab").split(u'\n');
    for (const QString &line : lines) {
        const QStringList fields = line.simplified().split(u' ');
        if (fields.size() < 4 || fields.at(0).startsWith(u'#') || fields.at(1) != u"/home") {
            continue;
        }
        *declared = true;
        const QString spec = fields.at(0);
        QString subvolume;
        for (const QString &option : fields.at(3).split(u',')) {
            if (option.startsWith(u"subvol=")) {
                subvolume = option.mid(7);
                while (subvolume.startsWith(u'/')) {
                    subvolume.remove(0, 1);
                }
            }
        }
        for (const OpenDisk &disk : disks) {
            const bool match = (spec.startsWith(u"UUID=") && disk.uuid.compare(unquote(spec.mid(5)), Qt::CaseInsensitive) == 0)
                || (spec.startsWith(u"LABEL=") && !disk.label.isEmpty() && disk.label == unquote(spec.mid(6))) || (spec.startsWith(u"/dev/") && disk.device == spec);
            if (!match) {
                continue;
            }
            const QString base = subvolume.isEmpty() ? disk.mountPoint : disk.mountPoint + u'/' + subvolume;
            if (QFileInfo(base).isDir()) {
                return base;
            }
        }
    }
    return {};
}

QString fileHeaderName(const QString &desktopFile)
{
    const QString text = readText(desktopFile, 256 * 1024);
    bool inEntry = false;
    for (const QString &line : text.split(u'\n')) {
        if (line.startsWith(u'[')) {
            inEntry = line.trimmed() == u"[Desktop Entry]";
        } else if (inEntry && line.startsWith(u"Name=")) {
            return line.mid(5).trimmed();
        }
    }
    return {};
}

}

QString systemName(const QString &root)
{
    QString text = readText(root + u"/etc/os-release");
    if (text.isEmpty()) {
        text = readText(root + u"/usr/lib/os-release");
    }
    if (text.isEmpty()) {
        return {};
    }
    QString name = keyValue(text, QStringLiteral("PRETTY_NAME"));
    if (name.isEmpty()) {
        name = keyValue(text, QStringLiteral("NAME")) + u' ' + keyValue(text, QStringLiteral("VERSION_ID"));
    }
    return name.trimmed();
}

QList<SourceSystem> findSystems(const QList<OpenDisk> &disks)
{
    QList<SourceSystem> systems;
    for (const OpenDisk &disk : disks) {
        QStringList candidates{disk.mountPoint};
        if (disk.type == u"btrfs") {
            const QFileInfoList subs = QDir(disk.mountPoint).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDir::Name);
            for (const QFileInfo &sub : subs) {
                if (!sub.fileName().startsWith(u'.') && !sub.fileName().startsWith(u"timeshift-btrfs")) {
                    candidates.append(sub.filePath());
                }
            }
        }
        for (const QString &candidate : std::as_const(candidates)) {
            const QString name = systemName(candidate);
            if (name.isEmpty()) {
                continue;
            }
            SourceSystem system;
            system.name = name;
            system.root = candidate;
            system.device = disk.device;
            system.diskLabel = disk.label;
            system.diskSize = disk.size;
            system.users = usersIn(candidate + u"/home");
            if (system.users.isEmpty()) {
                bool declared = false;
                const QString home = homeFromFstab(candidate, disks, &declared);
                if (!home.isEmpty()) {
                    system.users = usersIn(home);
                }
                // The usual names of a home subvolume next to the root one,
                // when the fstab names it in a way that cannot be matched.
                if (system.users.isEmpty() && disk.type == u"btrfs" && candidate != disk.mountPoint) {
                    for (const QString &name : {QStringLiteral("@home"), QStringLiteral("home")}) {
                        const QString sibling = disk.mountPoint + u'/' + name;
                        if (QFileInfo(sibling).isDir() && system.users.isEmpty()) {
                            system.users = usersIn(sibling);
                        }
                    }
                }
                system.homeMissing = system.users.isEmpty() && declared;
            }
            systems.append(system);
        }
    }
    return systems;
}

QList<FolderItem> homeFolders(const QString &home)
{
    struct Known {
        const char *key;
        const char *variable;
        const char *fallback;
    };
    static const Known known[] = {{"documents", "XDG_DOCUMENTS_DIR", "Documents"}, {"pictures", "XDG_PICTURES_DIR", "Pictures"},
                                  {"music", "XDG_MUSIC_DIR", "Music"},             {"videos", "XDG_VIDEOS_DIR", "Videos"},
                                  {"downloads", "XDG_DOWNLOAD_DIR", "Downloads"},  {"desktop", "XDG_DESKTOP_DIR", "Desktop"}};
    const QString dirs = readText(home + u"/.config/user-dirs.dirs", 64 * 1024);
    const QString canonicalHome = QFileInfo(home).canonicalFilePath();
    QList<FolderItem> result;
    for (const Known &entry : known) {
        QString path = keyValue(dirs, QLatin1String(entry.variable));
        path.replace(QStringLiteral("$HOME"), home);
        if (path.isEmpty() || path.contains(u"/../")) {
            path = home + u'/' + QLatin1String(entry.fallback);
        }
        const QFileInfo info(path);
        // A folder that is a link might lead out of the other system's home
        // into this one: never followed.
        if (!info.isDir() || info.isSymLink() || !info.canonicalFilePath().startsWith(canonicalHome + u'/')) {
            continue;
        }
        if (QDir(path).isEmpty(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot)) {
            continue;
        }
        result.append({QLatin1String(entry.key), path});
    }
    return result;
}

// ---- Browsers -------------------------------------------------------------

namespace
{

struct Root {
    const char *path;
    const char *app;
};

QString chromiumExtensionName(const QString &versionDir)
{
    const QJsonObject manifest = QJsonDocument::fromJson(readText(versionDir + u"/manifest.json", 1024 * 1024).toUtf8()).object();
    QString name = manifest.value(u"name").toString();
    if (name.startsWith(u"__MSG_") && name.endsWith(u"__")) {
        const QString key = name.mid(6, name.size() - 8);
        QStringList locales{manifest.value(u"default_locale").toString(), QStringLiteral("en"), QStringLiteral("en_US")};
        for (const QString &locale : std::as_const(locales)) {
            if (locale.isEmpty()) {
                continue;
            }
            const QJsonObject messages = QJsonDocument::fromJson(readText(versionDir + u"/_locales/" + locale + u"/messages.json", 1024 * 1024).toUtf8()).object();
            for (auto it = messages.begin(); it != messages.end(); ++it) {
                if (it.key().compare(key, Qt::CaseInsensitive) == 0) {
                    return it.value().toObject().value(u"message").toString();
                }
            }
        }
        return {};
    }
    return name;
}

void addFirefox(const QString &home, QList<BrowserItem> *items)
{
    static const Root roots[] = {{".mozilla/firefox", "Firefox"},
                                 {"snap/firefox/common/.mozilla/firefox", "Firefox"},
                                 {".var/app/org.mozilla.firefox/.mozilla/firefox", "Firefox"},
                                 {".librewolf", "LibreWolf"},
                                 {".var/app/io.gitlab.librewolf-community/.librewolf", "LibreWolf"}};
    for (const Root &root : roots) {
        const QString base = home + u'/' + QLatin1String(root.path);
        const QString ini = readText(base + u"/profiles.ini", 256 * 1024);
        if (ini.isEmpty()) {
            continue;
        }
        QString section;
        QHash<QString, QString> values;
        QList<QHash<QString, QString>> profiles;
        auto flush = [&] {
            if (section.startsWith(u"Profile")) {
                profiles.append(values);
            }
            values.clear();
        };
        for (const QString &raw : ini.split(u'\n')) {
            const QString line = raw.trimmed();
            if (line.startsWith(u'[') && line.endsWith(u']')) {
                flush();
                section = line.mid(1, line.size() - 2);
            } else if (line.contains(u'=')) {
                values.insert(line.section(u'=', 0, 0), line.section(u'=', 1));
            }
        }
        flush();
        for (const auto &profile : std::as_const(profiles)) {
            QString path = profile.value(QStringLiteral("Path"));
            if (path.isEmpty() || path.contains(u"/../")) {
                continue;
            }
            if (profile.value(QStringLiteral("IsRelative"), QStringLiteral("1")) == u"1") {
                path = base + u'/' + path;
            } else if (!path.startsWith(home + u'/')) {
                continue;
            }
            const QFileInfo dir(path);
            if (!dir.isDir() || dir.isSymLink()) {
                continue;
            }
            BrowserItem item;
            item.family = BrowserFamily::Firefox;
            item.app = QLatin1String(root.app);
            item.profileName = profile.value(QStringLiteral("Name"));
            item.path = path;
            item.id = QStringLiteral("%1:%2").arg(item.app, QFileInfo(path).fileName());
            if (QFileInfo::exists(path + u"/places.sqlite")) {
                const int rows = countRows(path + u"/places.sqlite",
                                           QStringLiteral("SELECT count(*) FROM moz_bookmarks b JOIN moz_places p ON p.id = b.fk WHERE b.type = 1 AND p.url NOT LIKE 'place:%'"));
                item.bookmarks = qMax(rows, 0);
            }
            const QJsonObject logins = QJsonDocument::fromJson(readText(path + u"/logins.json", 64 * 1024 * 1024).toUtf8()).object();
            item.passwords = logins.value(u"logins").toArray().size();
            item.passwordsMovable = item.passwords > 0 && QFileInfo::exists(path + u"/key4.db");
            const QJsonArray addons = QJsonDocument::fromJson(readText(path + u"/extensions.json", 64 * 1024 * 1024).toUtf8()).object().value(u"addons").toArray();
            for (const QJsonValue &value : addons) {
                const QJsonObject addon = value.toObject();
                const QString id = addon.value(u"id").toString();
                if (addon.value(u"type").toString() == u"extension" && addon.value(u"location").toString() == u"app-profile"
                    && QFileInfo::exists(path + u"/extensions/" + id + u".xpi")) {
                    const QString name = addon.value(u"defaultLocale").toObject().value(u"name").toString();
                    item.extensions.append(name.isEmpty() ? id : name);
                }
            }
            if (item.bookmarks > 0 || item.passwords > 0 || !item.extensions.isEmpty()) {
                items->append(item);
            }
        }
    }
}

void addChromium(const QString &home, QList<BrowserItem> *items)
{
    static const Root roots[] = {{".config/google-chrome", "Google Chrome"},
                                 {".config/chromium", "Chromium"},
                                 {".config/BraveSoftware/Brave-Browser", "Brave"},
                                 {".config/microsoft-edge", "Microsoft Edge"},
                                 {".var/app/com.google.Chrome/config/google-chrome", "Google Chrome"},
                                 {".var/app/org.chromium.Chromium/config/chromium", "Chromium"},
                                 {".var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser", "Brave"},
                                 {"snap/chromium/common/chromium", "Chromium"}};
    for (const Root &root : roots) {
        const QString base = home + u'/' + QLatin1String(root.path);
        if (!QFileInfo(base).isDir()) {
            continue;
        }
        const QJsonObject cache = QJsonDocument::fromJson(readText(base + u"/Local State", 16 * 1024 * 1024).toUtf8()).object().value(u"profile").toObject().value(u"info_cache").toObject();
        const QFileInfoList dirs = QDir(base).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDir::Name);
        for (const QFileInfo &dir : dirs) {
            if (dir.fileName() != u"Default" && !dir.fileName().startsWith(u"Profile ")) {
                continue;
            }
            if (!QFileInfo::exists(dir.filePath() + u"/Preferences")) {
                continue;
            }
            BrowserItem item;
            item.family = BrowserFamily::Chromium;
            item.app = QLatin1String(root.app);
            item.path = dir.filePath();
            item.profileName = cache.value(dir.fileName()).toObject().value(u"name").toString();
            if (item.profileName.isEmpty()) {
                item.profileName = dir.fileName();
            }
            item.id = QStringLiteral("%1:%2").arg(item.app, dir.fileName());
            item.bookmarks = bookmarkCount(chromiumBookmarks(item.path));
            item.passwords = qMax(countRows(item.path + u"/Login Data", QStringLiteral("SELECT count(*) FROM logins")), 0);
            item.passwordsMovable = false;
            const QFileInfoList extensions = QDir(item.path + u"/Extensions").entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks);
            for (const QFileInfo &extension : extensions) {
                const QFileInfoList versions = QDir(extension.filePath()).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDir::Name | QDir::Reversed);
                if (versions.isEmpty()) {
                    continue;
                }
                const QString name = chromiumExtensionName(versions.first().filePath());
                item.extensions.append(name.isEmpty() ? extension.fileName() : name);
            }
            if (item.bookmarks > 0 || item.passwords > 0 || !item.extensions.isEmpty()) {
                items->append(item);
            }
        }
    }
}

}

QList<BrowserItem> browserProfiles(const QString &home)
{
    QList<BrowserItem> items;
    addFirefox(home, &items);
    addChromium(home, &items);
    return items;
}

// ---- Apps ------------------------------------------------------------------

QList<FlatpakApp> flatpakApps(const QString &root, const QString &home, const QStringList &installedHere)
{
    static const QRegularExpression valid(QStringLiteral("^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)+$"));
    const QSet<QString> have(installedHere.begin(), installedHere.end());
    QList<FlatpakApp> apps;
    QSet<QString> seen;
    const QStringList bases{QString(root + u"/var/lib/flatpak/app"), QString(home + u"/.local/share/flatpak/app")};
    for (const QString &base : bases) {
        const QFileInfoList dirs = QDir(base).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDir::Name);
        for (const QFileInfo &dir : dirs) {
            const QString id = dir.fileName();
            if (!valid.match(id).hasMatch() || have.contains(id) || seen.contains(id)) {
                continue;
            }
            seen.insert(id);
            FlatpakApp app;
            app.id = id;
            app.name = fileHeaderName(dir.filePath() + u"/current/active/export/share/applications/" + id + u".desktop");
            if (app.name.isEmpty()) {
                app.name = id.section(u'.', -1);
            }
            apps.append(app);
        }
    }
    return apps;
}

namespace
{

struct Equivalent {
    const char *source;
    const char *debian;
    const char *flatpak;
    const char *reason;
};

// Programs whose package has another name here, that Debian does not carry,
// or that this system already brings. Flatpak ids are Flathub's.
const Equivalent equivalents[] = {
    {"google-chrome-stable", "", "com.google.Chrome", ""},
    {"google-chrome", "", "com.google.Chrome", ""},
    {"brave-browser", "", "com.brave.Browser", ""},
    {"microsoft-edge-stable", "", "com.microsoft.Edge", ""},
    {"spotify-client", "", "com.spotify.Client", ""},
    {"discord", "", "com.discordapp.Discord", ""},
    {"code", "", "com.visualstudio.code", ""},
    {"visual-studio-code-bin", "", "com.visualstudio.code", ""},
    {"slack-desktop", "", "com.slack.Slack", ""},
    {"zoom", "", "us.zoom.Zoom", ""},
    {"steam", "", "com.valvesoftware.Steam", ""},
    {"steam-launcher", "", "com.valvesoftware.Steam", ""},
    {"steam-installer", "", "com.valvesoftware.Steam", ""},
    {"signal-desktop", "", "org.signal.Signal", ""},
    {"obsidian", "", "md.obsidian.Obsidian", ""},
    {"firefox", "", "", "browser"},
    {"firefox-esr", "", "", "browser"},
    {"thunderbird", "", "", "present"},
    {"vlc", "", "", "present"},
};

// Parts of the other system's own desktop, not programs the person chose.
bool belongsToDesktop(const QString &name)
{
    static const QRegularExpression pattern(
        QStringLiteral("^(gnome-|ubuntu-|kubuntu-|xubuntu-|lubuntu-|mint-|linuxmint|cinnamon|nemo|nautilus|software-properties|update-manager|update-notifier|apport|yelp|snapd|"
                       "language-selector|gdebi|ibus|im-config|plasma-|kde-|systemsettings|dolphin|kwin|xfce4-|mate-|budgie-|cosmic-|pop-|gdm|lightdm|sddm|"
                       "gufw|printer-driver|cups|bluez|network-manager|nm-|pavucontrol-qt$|ubiquity|calamares|timeshift$|usb-creator|transmission-common|libreoffice-(help|l10n|style))"));
    return pattern.match(name).hasMatch();
}

NativeApp equivalentOf(const QString &name, const QString &display)
{
    NativeApp app;
    app.name = display.isEmpty() ? name : display;
    app.debian = name;
    for (const Equivalent &entry : equivalents) {
        if (name == QLatin1String(entry.source)) {
            app.debian = QLatin1String(entry.debian);
            app.flatpak = QLatin1String(entry.flatpak);
            app.reason = QLatin1String(entry.reason);
            return app;
        }
    }
    if (name.startsWith(u"libreoffice-")) {
        app.name = QStringLiteral("LibreOffice");
        app.debian = QStringLiteral("libreoffice");
    }
    return app;
}

QList<NativeApp> finish(QList<NativeApp> apps)
{
    QSet<QString> seen;
    QList<NativeApp> result;
    for (const NativeApp &app : std::as_const(apps)) {
        const QString key = app.debian.isEmpty() ? app.flatpak : app.debian;
        if (key.isEmpty() && app.reason.isEmpty()) {
            continue;
        }
        if (seen.contains(app.name)) {
            continue;
        }
        seen.insert(app.name);
        result.append(app);
    }
    std::sort(result.begin(), result.end(), [](const NativeApp &a, const NativeApp &b) {
        return a.name.compare(b.name, Qt::CaseInsensitive) < 0;
    });
    return result;
}

bool listHasLauncher(const QString &listFile, QString *launcher)
{
    QFile file(listFile);
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    while (!file.atEnd()) {
        const QByteArray line = file.readLine().trimmed();
        if (line.startsWith("/usr/share/applications/") && line.endsWith(".desktop")) {
            *launcher = QString::fromUtf8(line);
            return true;
        }
    }
    return false;
}

QList<NativeApp> dpkgApps(const QString &root)
{
    QSet<QString> automatic;
    const QString states = readText(root + u"/var/lib/apt/extended_states");
    for (const QString &paragraph : states.split(QStringLiteral("\n\n"))) {
        if (keyValue(paragraph, QStringLiteral("Auto-Installed")).isEmpty()) {
            // The key has a space after the colon in this file.
        }
        QString package;
        bool autoInstalled = false;
        for (const QString &line : paragraph.split(u'\n')) {
            if (line.startsWith(u"Package:")) {
                package = line.mid(8).trimmed();
            } else if (line.startsWith(u"Auto-Installed:")) {
                autoInstalled = line.mid(15).trimmed() == u"1";
            }
        }
        if (autoInstalled && !package.isEmpty()) {
            automatic.insert(package);
        }
    }
    QList<NativeApp> apps;
    const QString status = readText(root + u"/var/lib/dpkg/status");
    for (const QString &paragraph : status.split(QStringLiteral("\n\n"))) {
        QString package;
        QString arch;
        bool installed = false;
        for (const QString &line : paragraph.split(u'\n')) {
            if (line.startsWith(u"Package: ")) {
                package = line.mid(9).trimmed();
            } else if (line.startsWith(u"Architecture: ")) {
                arch = line.mid(14).trimmed();
            } else if (line.startsWith(u"Status: ")) {
                installed = line.trimmed().endsWith(u" installed");
            }
        }
        if (!installed || package.isEmpty() || automatic.contains(package) || belongsToDesktop(package)) {
            continue;
        }
        QString launcher;
        if (!listHasLauncher(root + u"/var/lib/dpkg/info/" + package + u".list", &launcher)
            && !listHasLauncher(root + u"/var/lib/dpkg/info/" + package + u':' + arch + u".list", &launcher)) {
            continue;
        }
        apps.append(equivalentOf(package, fileHeaderName(root + launcher)));
    }
    return apps;
}

QList<NativeApp> pacmanApps(const QString &root)
{
    QList<NativeApp> apps;
    const QFileInfoList dirs = QDir(root + u"/var/lib/pacman/local").entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QFileInfo &dir : dirs) {
        const QString desc = readText(dir.filePath() + u"/desc", 1024 * 1024);
        QString name;
        bool dependency = false;
        const QStringList lines = desc.split(u'\n');
        for (int i = 0; i + 1 < lines.size(); ++i) {
            if (lines.at(i) == u"%NAME%") {
                name = lines.at(i + 1).trimmed();
            } else if (lines.at(i) == u"%REASON%") {
                dependency = lines.at(i + 1).trimmed() == u"1";
            }
        }
        if (name.isEmpty() || dependency || belongsToDesktop(name)) {
            continue;
        }
        const QString files = readText(dir.filePath() + u"/files", 4 * 1024 * 1024);
        QString display;
        for (const QString &line : files.split(u'\n')) {
            if (line.startsWith(u"usr/share/applications/") && line.endsWith(u".desktop")) {
                display = fileHeaderName(root + u'/' + line);
                apps.append(equivalentOf(name, display));
                break;
            }
        }
    }
    return apps;
}

}

QList<NativeApp> nativeApps(const QString &root, bool *unreadable)
{
    if (unreadable) {
        *unreadable = false;
    }
    if (QFileInfo::exists(root + u"/var/lib/dpkg/status")) {
        return finish(dpkgApps(root));
    }
    if (QFileInfo(root + u"/var/lib/pacman/local").isDir()) {
        return finish(pacmanApps(root));
    }
    if (unreadable) {
        *unreadable = QFileInfo::exists(root + u"/var/lib/rpm") || QFileInfo::exists(root + u"/usr/lib/sysimage/rpm");
    }
    return {};
}

bool hasWifiFolder(const QString &root)
{
    return QFileInfo(root + u"/etc/NetworkManager/system-connections").isDir();
}

}
