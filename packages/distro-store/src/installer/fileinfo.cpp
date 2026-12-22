// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "fileinfo.h"

#include <appimage/appimage.h>

#include <KArchive>
#include <KArchiveDirectory>
#include <KArchiveEntry>
#include <KArchiveFile>
#include <KLocalizedString>
#include <KTar>
#include <KZip>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLibrary>
#include <QLocale>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <QVersionNumber>

#include <algorithm>

#include <sys/xattr.h>
#include <memory>

using namespace Qt::StringLiterals;

namespace FileInfo
{
namespace
{
QByteArray head(const QString &path, qint64 size)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return file.read(size);
}

QByteArray run(const QString &program, const QStringList &arguments, int seconds = 20)
{
    QProcess process;
    process.setProcessChannelMode(QProcess::SeparateChannels);
    process.start(program, arguments);
    if (!process.waitForFinished(seconds * 1000) || process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0) {
        process.kill();
        return {};
    }
    return process.readAllStandardOutput();
}

QString sizeText(qint64 bytes)
{
    return QLocale().formattedDataSize(bytes, 1, QLocale::DataSizeSIFormat);
}

bool isImage(const QByteArray &data)
{
    return data.startsWith("\x89PNG") || data.startsWith("<svg") || data.startsWith("<?xml") || data.startsWith("/* XPM */");
}

QString prettyName(const QString &name)
{
    QString text = name;
    text.replace(u'-', u' ').replace(u'_', u' ');
    if (!text.isEmpty()) {
        text[0] = text[0].toUpper();
    }
    return text;
}

// The first of the archive's file entries, depth first, below a directory.
struct Member {
    QString path;
    qint64 size = 0;
    int mode = 0;
    bool executable = false;
};

void walk(const KArchiveDirectory *dir, const QString &prefix, QList<Member> *members, int *count)
{
    const QStringList names = dir->entries();
    for (const QString &name : names) {
        if (++*count > 40000) {
            return;
        }
        const KArchiveEntry *entry = dir->entry(name);
        if (!entry) {
            continue;
        }
        const QString path = prefix + name;
        if (entry->isDirectory()) {
            walk(static_cast<const KArchiveDirectory *>(entry), path + u'/', members, count);
        } else if (entry->isFile()) {
            auto file = static_cast<const KArchiveFile *>(entry);
            members->append({path, file->size(), int(entry->permissions()), (entry->permissions() & 0111) != 0});
        }
    }
}

std::unique_ptr<KArchive> openArchive(const QString &path)
{
    std::unique_ptr<KArchive> archive;
    if (head(path, 4).startsWith("PK")) {
        archive = std::make_unique<KZip>(path);
    } else {
        archive = std::make_unique<KTar>(path);
    }
    if (!archive->open(QIODevice::ReadOnly)) {
        return nullptr;
    }
    return archive;
}

bool isElf(const KArchiveDirectory *root, const QString &path)
{
    const KArchiveEntry *entry = root->entry(path);
    if (!entry || !entry->isFile()) {
        return false;
    }
    std::unique_ptr<QIODevice> device(static_cast<const KArchiveFile *>(entry)->createDevice());
    return device && device->read(4) == QByteArray("\x7f" "ELF");
}

Info readArchive(const QString &path)
{
    Info info;
    info.kind = Kind::Unknown;
    auto archive = openArchive(path);
    if (!archive) {
        return info;
    }
    const KArchiveDirectory *root = archive->directory();
    QList<Member> members;
    int count = 0;
    walk(root, QString(), &members, &count);
    if (members.isEmpty()) {
        return info;
    }

    // One folder holding everything: its name is the app's.
    QString top;
    bool single = true;
    for (const Member &member : members) {
        const QString first = member.path.section(u'/', 0, 0);
        if (member.path.contains(u'/') && (top.isEmpty() || top == first)) {
            top = first;
        } else {
            single = false;
            break;
        }
    }
    if (!single) {
        top.clear();
    }
    info.topDir = top;
    QString base = QFileInfo(path).fileName();
    base = nameFromFile(base);
    info.title = prettyName(top.isEmpty() ? base : nameFromFile(top));
    info.version = [&] {
        static const QRegularExpression version(uR"((\d+(?:\.\d+)+))"_s);
        const auto match = version.match(top.isEmpty() ? QFileInfo(path).fileName() : top);
        return match.hasMatch() ? match.captured(1) : QString();
    }();

    // Files that only a programmer's build tools read. A folder with one of
    // these at its top is source code, even when a stray program sits in it.
    static const QStringList buildMarkers = {u"configure"_s, u"configure.ac"_s, u"Makefile"_s, u"makefile"_s, u"GNUmakefile"_s, u"CMakeLists.txt"_s,
                                             u"meson.build"_s, u"setup.py"_s, u"Makefile.am"_s};
    // Files that also ship inside finished apps: they mark source code only
    // when no ready-to-run program is found.
    static const QStringList weakMarkers = {u"pyproject.toml"_s, u"Cargo.toml"_s, u"go.mod"_s, u"package.json"_s};
    bool buildSource = false;
    bool weakSource = false;
    for (const Member &member : members) {
        const QString relative = top.isEmpty() ? member.path : member.path.mid(top.size() + 1);
        if (relative.contains(u'/')) {
            continue;
        }
        if (buildMarkers.contains(relative)) {
            buildSource = true;
        } else if (weakMarkers.contains(relative)) {
            weakSource = true;
        }
    }
    const bool source = buildSource || weakSource;

    // The program: a ready-to-run file near the top.
    QString exe;
    int best = -1;
    for (const Member &member : members) {
        const QString file = member.path.section(u'/', -1);
        const int depth = member.path.count(u'/') - (top.isEmpty() ? 0 : 1);
        if (!member.executable || depth > 2 || file.endsWith(u".so"_s) || file.contains(u".so."_s) || file.endsWith(u".sh"_s)
            || file.contains(u"sandbox"_s, Qt::CaseInsensitive) || file.contains(u"crashpad"_s, Qt::CaseInsensitive)
            || file.contains(u"crashhandler"_s, Qt::CaseInsensitive) || file == u"chrome_crashpad_handler"_s) {
            continue;
        }
        if (!isElf(root, member.path)) {
            continue;
        }
        int score = 1000 - depth * 100 + int(std::min<qint64>(member.size / 1000000, 90));
        const QString lowerFile = file.toLower();
        const QString lowerTop = (top.isEmpty() ? base : top).toLower();
        if (lowerFile == lowerTop || lowerTop.startsWith(lowerFile) || lowerFile.startsWith(lowerTop.section(u'-', 0, 0))) {
            score += 500;
        }
        if (score > best) {
            best = score;
            exe = member.path;
        }
    }

    // Its menu entry, when it brings one, and a picture.
    QString desktopMember;
    for (const Member &member : members) {
        if (member.path.endsWith(u".desktop"_s) && member.path.count(u'/') <= 3) {
            desktopMember = member.path;
            break;
        }
    }
    if (!desktopMember.isEmpty()) {
        const auto entry = root->entry(desktopMember);
        if (entry && entry->isFile()) {
            const QByteArray text = static_cast<const KArchiveFile *>(entry)->data();
            info.desktopName = desktopValue(text, u"Name"_s);
            info.desktopIcon = desktopValue(text, u"Icon"_s);
            info.desktopComment = desktopValue(text, u"Comment"_s);
            info.desktopCategories = desktopValue(text, u"Categories"_s);
        }
    }
    if (!info.desktopName.isEmpty()) {
        info.title = info.desktopName;
    }
    QString icon;
    int iconScore = -1;
    const QString exeBase = exe.section(u'/', -1).toLower();
    for (const Member &member : members) {
        const QString file = member.path.section(u'/', -1);
        const QString stem = QFileInfo(file).completeBaseName().toLower();
        if (!(file.endsWith(u".png"_s) || file.endsWith(u".svg"_s)) || member.size > 3000000) {
            continue;
        }
        int score = 10 - member.path.count(u'/');
        if (stem == exeBase || (!info.desktopIcon.isEmpty() && stem == info.desktopIcon.toLower())) {
            score += 100;
        } else if (stem == u"icon"_s || stem == u"logo"_s || stem.contains(exeBase)) {
            score += 50;
        } else if (!member.path.contains(u"icon"_s, Qt::CaseInsensitive) && !member.path.contains(u"/resources/"_s, Qt::CaseInsensitive)) {
            // Electron apps keep their pictures in resources/ (Nightly 4,
            // item 32); the larger a picture there, the likelier it is
            // the app's icon.
            continue;
        }
        score += int(std::min<qint64>(member.size / 20000, 20));
        if (score > iconScore) {
            iconScore = score;
            icon = member.path;
        }
    }
    info.iconMember = icon;
    if (!icon.isEmpty()) {
        const auto entry = root->entry(icon);
        if (entry && entry->isFile()) {
            info.icon = static_cast<const KArchiveFile *>(entry)->data();
            if (!isImage(info.icon)) {
                info.icon.clear();
                info.iconMember.clear();
            }
        }
    }

    qint64 total = 0;
    for (const Member &member : members) {
        total += member.size;
    }
    info.facts << i18nc("@info %1 a number of files, %2 a size", "%1 files, %2 once opened", QLocale().toString(qlonglong(members.size())), sizeText(total));

    if (!exe.isEmpty() && !buildSource) {
        info.kind = Kind::AppArchive;
        info.exePath = exe;
        info.summary = i18nc("@info", "This is an app that is ready to run.");
    } else if (source) {
        info.kind = Kind::SourceArchive;
        info.searchQuery = info.title;
        info.summary = i18nc("@info", "This is the source code of an app: the instructions a programmer writes, which must be turned into an app before it can run.");
    } else {
        info.kind = Kind::FilesArchive;
        info.summary = i18nc("@info", "This is a compressed folder of files.");
    }
    return info;
}

Info readDeb(const QString &path)
{
    Info info;
    info.kind = Kind::Deb;
    const QString fields = QString::fromUtf8(run(u"dpkg-deb"_s, {u"-f"_s, path, u"Package"_s, u"Version"_s, u"Architecture"_s, u"Installed-Size"_s, u"Description"_s}));
    if (fields.isEmpty()) {
        info.kind = Kind::Unknown;
        return info;
    }
    QString description;
    qint64 installedKb = 0;
    QString arch;
    QString lastKey;
    const QStringList lines = fields.split(u'\n');
    for (const QString &line : lines) {
        if (line.startsWith(u' ') && lastKey == u"Description"_s) {
            const QString text = line.trimmed();
            description += (text == u"."_s ? u"\n"_s : u" "_s + text);
            continue;
        }
        const int colon = line.indexOf(u':');
        if (colon < 0) {
            continue;
        }
        lastKey = line.left(colon);
        const QString value = line.mid(colon + 1).trimmed();
        if (lastKey == u"Package"_s) {
            info.debName = value;
        } else if (lastKey == u"Version"_s) {
            info.version = value;
        } else if (lastKey == u"Architecture"_s) {
            arch = value;
        } else if (lastKey == u"Installed-Size"_s) {
            installedKb = value.toLongLong();
        } else if (lastKey == u"Description"_s) {
            info.summary = value;
        }
    }
    Q_UNUSED(description)

    // The menu entry inside it gives the app's name and picture.
    const QByteArray tar = run(u"sh"_s, {u"-c"_s, uR"(dpkg-deb --fsys-tarfile "$1" | tar -t)"_s, u"sh"_s, path}, 30);
    const QStringList files = QString::fromUtf8(tar).split(u'\n', Qt::SkipEmptyParts);
    int fileCount = 0;
    QString desktop;
    for (const QString &file : files) {
        if (!file.endsWith(u'/')) {
            ++fileCount;
        }
        if (desktop.isEmpty() && file.contains(u"/usr/share/applications/"_s) && file.endsWith(u".desktop"_s)) {
            desktop = file;
        }
    }
    info.title = prettyName(info.debName);
    if (!desktop.isEmpty()) {
        info.debDesktop = desktop.section(u'/', -1);
        const QByteArray text = run(u"sh"_s, {u"-c"_s, uR"(dpkg-deb --fsys-tarfile "$1" | tar -xO "$2")"_s, u"sh"_s, path, desktop});
        const QString name = desktopValue(text, u"Name"_s);
        if (!name.isEmpty()) {
            info.title = name;
        }
    }
    const QString scripts = QString::fromUtf8(run(u"sh"_s, {u"-c"_s, uR"(dpkg-deb --ctrl-tarfile "$1" | tar -t)"_s, u"sh"_s, path}));
    for (const QString &script : {u"preinst"_s, u"postinst"_s, u"prerm"_s, u"postrm"_s}) {
        if (scripts.contains(u"./"_s + script + u'\n') || scripts.contains(u"\n"_s + script + u'\n')) {
            info.debHasScripts = true;
        }
    }

    if (installedKb > 0) {
        info.facts << i18nc("@info %1 a number of files, %2 a size", "Adds %1 files, about %2", QLocale().toString(qlonglong(fileCount)), sizeText(installedKb * 1024));
    } else {
        info.facts << i18ncp("@info %1 a number of files", "Adds %1 file", "Adds %1 files", fileCount);
    }
    if (!desktop.isEmpty()) {
        info.facts << i18nc("@info", "Adds an app to the menu");
    }
    if (info.debHasScripts) {
        info.facts << i18nc("@info", "Runs its own setup steps while it installs");
    }

    const QString here = QString::fromUtf8(run(u"dpkg"_s, {u"--print-architecture"_s})).trimmed();
    if (!arch.isEmpty() && arch != u"all"_s && !here.isEmpty() && arch != here) {
        info.blocked = i18nc("@info %1 a kind of processor", "This file was made for another kind of computer (%1), so it cannot be installed here.", arch);
        info.searchQuery = info.title;
    }
    return info;
}

Info readAppImage(const QString &path)
{
    Info info;
    info.kind = Kind::AppImage;
    info.title = prettyName(nameFromFile(QFileInfo(path).fileName()));
    QByteArray desktop;
    char **files = appimage_list_files(path.toUtf8().constData());
    QString desktopFile;
    QSet<QString> members;
    if (files) {
        for (char **file = files; *file; ++file) {
            const QString name = QString::fromUtf8(*file);
            members.insert(name);
            if (desktopFile.isEmpty() && !name.contains(u'/') && name.endsWith(u".desktop"_s)) {
                desktopFile = name;
            }
        }
        appimage_string_list_free(files);
    }
    // Only what the file lists is asked for: the library complains aloud
    // about every name it does not find.
    auto readMember = [&path, &members](const QString &member) {
        char *buffer = nullptr;
        unsigned long size = 0;
        QByteArray data;
        if (members.contains(member) && appimage_read_file_into_buffer_following_symlinks(path.toUtf8().constData(), member.toUtf8().constData(), &buffer, &size) && buffer) {
            data = QByteArray(buffer, qsizetype(size));
        }
        free(buffer);
        return data;
    };
    if (!desktopFile.isEmpty()) {
        desktop = readMember(desktopFile);
        info.desktopName = desktopValue(desktop, u"Name"_s);
        info.desktopIcon = desktopValue(desktop, u"Icon"_s);
        info.desktopComment = desktopValue(desktop, u"Comment"_s);
        info.desktopCategories = desktopValue(desktop, u"Categories"_s);
        info.version = desktopValue(desktop, u"X-AppImage-Version"_s);
    }
    if (!info.desktopName.isEmpty()) {
        info.title = info.desktopName;
    }
    info.summary = info.desktopComment.isEmpty() ? i18nc("@info", "This app comes in a single file and runs from where it is kept.") : info.desktopComment;

    // The picture: .DirIcon first (usually a link to the real file, which
    // the library follows), then the icon the menu entry names.
    QByteArray icon = readMember(u".DirIcon"_s);
    if (!isImage(icon)) {
        icon.clear();
    }
    if (icon.isEmpty() && !info.desktopIcon.isEmpty()) {
        QStringList names = {info.desktopIcon + u".png"_s, info.desktopIcon + u".svg"_s, info.desktopIcon, info.desktopIcon + u".xpm"_s};
        for (const int size : {512, 256, 128, 96, 64, 48, 32}) {
            names << QStringLiteral("usr/share/icons/hicolor/%1x%1/apps/%2.png").arg(size).arg(info.desktopIcon);
        }
        names << u"usr/share/icons/hicolor/scalable/apps/"_s + info.desktopIcon + u".svg"_s << u"usr/share/pixmaps/"_s + info.desktopIcon + u".png"_s;
        for (const QString &name : std::as_const(names)) {
            const QByteArray data = readMember(name);
            if (isImage(data)) {
                icon = data;
                break;
            }
        }
    }
    info.icon = icon;

    info.facts << i18nc("@info %1 a size", "%1 in one file", sizeText(QFileInfo(path).size()));
    return info;
}

Info readFlatpakRef(const QString &path)
{
    Info info;
    info.kind = Kind::FlatpakRef;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        info.kind = Kind::Unknown;
        return info;
    }
    const QString text = QString::fromUtf8(file.read(65536));
    auto value = [&text](const QString &key) {
        const QRegularExpression pattern(u"^"_s + key + uR"(=(.*)$)"_s, QRegularExpression::MultilineOption);
        const auto match = pattern.match(text);
        return match.hasMatch() ? match.captured(1).trimmed() : QString();
    };
    const QString id = value(u"Name"_s);
    if (id.isEmpty()) {
        info.kind = Kind::Unknown;
        return info;
    }
    // Flathub's own files say "<id> from flathub": the app's name is the
    // last part of its id.
    info.title = value(u"Title"_s);
    static const QRegularExpression source(uR"(\s+from\s+\S+$)"_s);
    info.title.remove(source);
    if (info.title.isEmpty() || info.title == id) {
        info.title = prettyName(id.section(u'.', -1));
    }
    info.debName = id;
    info.summary = i18nc("@info", "This opens an app that runs in a protected space, so it can only reach the files you let it reach.");
    const QString url = value(u"Url"_s);
    if (!url.isEmpty()) {
        info.facts << i18nc("@info %1 a web address", "Downloaded from %1", QUrl(url).host());
    }
    return info;
}
}

QString slug(const QString &text)
{
    QString out;
    for (const QChar c : text.toLower()) {
        if (c.isLetterOrNumber() && c.unicode() < 128) {
            out += c;
        } else if (!out.isEmpty() && !out.endsWith(u'-')) {
            out += u'-';
        }
    }
    while (out.endsWith(u'-')) {
        out.chop(1);
    }
    return out.isEmpty() ? u"app"_s : out;
}

QString nameFromFile(const QString &fileName)
{
    QString name = fileName;
    static const QStringList endings = {u".appimage"_s, u".tar.gz"_s, u".tar.xz"_s, u".tar.bz2"_s, u".tar.zst"_s, u".tgz"_s, u".txz"_s, u".zip"_s, u".tar"_s, u".rpm"_s, u".deb"_s};
    for (const QString &ending : endings) {
        if (name.endsWith(ending, Qt::CaseInsensitive)) {
            name.chop(ending.size());
            break;
        }
    }
    // Drop the version and the kind of computer: "Liner-0.2.11-x86_64" is "Liner".
    static const QRegularExpression tail(uR"([-_. ](v?\d.*|x86[-_]64|amd64|linux.*|arm64|aarch64)$)"_s, QRegularExpression::CaseInsensitiveOption);
    name.remove(tail);
    return name.isEmpty() ? fileName : name;
}

bool cameFromInternet(const QString &path, const QString &downloadsDir)
{
    const QByteArray native = QFile::encodeName(path);
    if (getxattr(native.constData(), "user.xdg.origin.url", nullptr, 0) > 0) {
        return true;
    }
    if (downloadsDir.isEmpty()) {
        return false;
    }
    const QString canonical = QFileInfo(path).canonicalFilePath();
    return canonical.startsWith(QDir::cleanPath(downloadsDir) + u'/');
}

Installed findInstalled(const QString &applicationsDir, const QString &appsDir, const QString &slugName)
{
    Installed found;
    const QString entry = applicationsDir + u"/@DISTRO_ID@-app-"_s + slugName + u".desktop"_s;
    QFile file(entry);
    if (!file.open(QIODevice::ReadOnly)) {
        return found;
    }
    const QByteArray text = file.readAll();
    if (desktopValue(text, u"X-@DISTRO_BRAND@-Local-Kind"_s) != u"folder"_s) {
        return found;
    }
    // Only a folder directly inside the Applications folder is ours to replace.
    const QString folder = QDir::cleanPath(desktopValue(text, u"X-@DISTRO_BRAND@-Local-Path"_s));
    const QString root = QDir::cleanPath(appsDir);
    const QFileInfo info(folder);
    if (folder.isEmpty() || QFileInfo(folder).absolutePath() != root || !info.isDir() || info.isSymLink()) {
        return found;
    }
    found.entry = entry;
    found.folder = folder;
    found.version = desktopValue(text, u"X-@DISTRO_BRAND@-Local-Version"_s);
    return found;
}

int compareVersions(const QString &candidate, const QString &installed)
{
    if (candidate.isEmpty() || installed.isEmpty()) {
        return 0;
    }
    return QVersionNumber::compare(QVersionNumber::fromString(candidate), QVersionNumber::fromString(installed));
}

bool hasFuse()
{
    QLibrary library(u"fuse"_s, 2);
    return library.load();
}

QString desktopValue(const QByteArray &text, const QString &key)
{
    bool inGroup = false;
    const QByteArray wanted = key.toUtf8() + '=';
    const QList<QByteArray> lines = text.split('\n');
    for (const QByteArray &raw : lines) {
        const QByteArray line = raw.trimmed();
        if (line.startsWith('[')) {
            inGroup = line == "[Desktop Entry]";
            continue;
        }
        if (inGroup && line.startsWith(wanted)) {
            return QString::fromUtf8(line.mid(wanted.size())).trimmed();
        }
    }
    return {};
}

Kind detect(const QString &path)
{
    const QString lower = path.toLower();
    if (lower.endsWith(u".flatpakref"_s)) {
        return Kind::FlatpakRef;
    }
    if (lower.endsWith(u".flatpak"_s)) {
        return Kind::FlatpakBundle;
    }
    const QByteArray start = head(path, 1024);
    if (start.startsWith("!<arch>\ndebian-binary")) {
        return Kind::Deb;
    }
    if (start.size() > 11 && start.startsWith("\x7f" "ELF") && start[8] == 'A' && start[9] == 'I' && (start[10] == 1 || start[10] == 2)) {
        return Kind::AppImage;
    }
    if (start.startsWith("\xed\xab\xee\xdb")) {
        return Kind::Rpm;
    }
    if (start.startsWith("MZ")) {
        return Kind::Windows;
    }
    if (start.startsWith("PK\x03\x04") || start.startsWith("\x1f\x8b") || start.startsWith("\xfd" "7zXZ") || start.startsWith("BZh")
        || start.startsWith("\x28\xb5\x2f\xfd") || (start.size() > 262 && start.mid(257, 5) == "ustar")) {
        return Kind::FilesArchive;
    }
    return Kind::Unknown;
}

Info read(const QString &path, Kind kind)
{
    switch (kind) {
    case Kind::Deb:
        return readDeb(path);
    case Kind::AppImage:
        return readAppImage(path);
    case Kind::FlatpakRef:
        return readFlatpakRef(path);
    case Kind::FlatpakBundle: {
        Info info;
        info.kind = kind;
        info.title = prettyName(nameFromFile(QFileInfo(path).completeBaseName()));
        info.summary = i18nc("@info", "This is an app that runs in a protected space, so it can only reach the files you let it reach.");
        info.facts << i18nc("@info %1 a size", "%1 in one file", sizeText(QFileInfo(path).size()));
        return info;
    }
    case Kind::Rpm: {
        Info info;
        info.kind = kind;
        info.title = prettyName(nameFromFile(QFileInfo(path).fileName()));
        info.searchQuery = info.title;
        info.summary = i18nc("@info", "This file was made for other kinds of Linux (Fedora, openSUSE and similar). It cannot be installed on this computer.");
        return info;
    }
    case Kind::FilesArchive:
    case Kind::AppArchive:
    case Kind::SourceArchive:
        return readArchive(path);
    default: {
        Info info;
        info.kind = kind;
        return info;
    }
    }
}
}
